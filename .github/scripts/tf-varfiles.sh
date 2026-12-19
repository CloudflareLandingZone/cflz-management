#!/usr/bin/env bash

# tf-varfiles.sh <layer_dir> <scope_dir>
#
# Prints the variable arguments a given layer needs for a given scope, one per
# line, with paths relative to the LAYER directory (so the caller can `cd` into
# the layer and pass them straight to terraform).
#
# A scope is where a layer's config lives: the account folder itself (the
# platform scope) or one environment folder inside it.
#
#   $ .github/scripts/tf-varfiles.sh deployment/layers/waf deployment/accounts/account_a/prod
#   -var-file=../../accounts/account_a/account.tfvars
#   -var-file=../../accounts/account_a/prod/waf.tfvars
#   -var-file=../../accounts/account_a/prod/zones.tfvars
#
# An environment folder inherits account.tfvars from the account folder above it
# and nothing else: it is the same Cloudflare account, and no other platform
# file may leak into a workload plan.
#
# A layer that declares a required `zones` variable, in a scope with no zone
# inventory, gets `-var=zones={}`. Account-level config (an audit Logpush job, a
# private tunnel, an account-wide alert) names no zone, and a key that names
# nothing still fails the layer's preflight.
#
# A layer that declares `folder_scope` gets `-var=folder_scope=<platform|env>`.
#
# Fails if two of the selected files assign the same variable: Terraform would
# silently keep the last -var-file. The layer's own defaults.auto.tfvars is not
# passed here and is meant to be overridden.

set -euo pipefail

LAYER_DIR="${1:?usage: tf-varfiles.sh <layer_dir> <scope_dir>}"
SCOPE_DIR="${2:?usage: tf-varfiles.sh <layer_dir> <scope_dir>}"
SCOPE_DIR="${SCOPE_DIR%/}"

[[ -d "$LAYER_DIR" ]] || { echo "no such layer directory: $LAYER_DIR" >&2; exit 1; }
[[ -d "$SCOPE_DIR" ]] || { echo "no such scope directory: $SCOPE_DIR" >&2; exit 1; }

shopt -s nullglob

# Read once, and never empty: with nullglob an empty list would send grep -r
# searching the whole working directory and awk reading stdin.
TF_FILES=("$LAYER_DIR"/*.tf)
[[ ${#TF_FILES[@]} -gt 0 ]] || { echo "no .tf files in layer directory: $LAYER_DIR" >&2; exit 1; }

# An environment folder is one directly inside an account folder, i.e. two
# levels below accounts/. Detected by position, not by account.tfvars, so an
# environment carrying its own account.tfvars is refused even when the account
# folder has none.
CANDIDATES=()
SCOPE_NAME="platform"
if [[ "$(basename "$(dirname "$(dirname "$(realpath -m "$SCOPE_DIR")")")")" == "accounts" ]]; then
  SCOPE_NAME="$(basename "$SCOPE_DIR")"
  PARENT_ACCOUNT_FILE="$(dirname "$SCOPE_DIR")/account.tfvars"
  if [[ -f "$SCOPE_DIR/account.tfvars" ]]; then
    echo "ERROR: $SCOPE_DIR/account.tfvars must not exist." >&2
    echo "       An environment folder inherits $PARENT_ACCOUNT_FILE." >&2
    exit 1
  fi
  [[ -f "$PARENT_ACCOUNT_FILE" ]] && CANDIDATES+=("$PARENT_ACCOUNT_FILE")
fi

CANDIDATES+=("$SCOPE_DIR"/*.tfvars)

# Top-level variable assignments in a tfvars file. Anchored at column 0 so
# nested object keys (which are always indented in this repository) are ignored.
tfvars_assignments() {
  grep -oE '^[a-zA-Z_][a-zA-Z0-9_]*[[:space:]]*=' "$1" 2>/dev/null \
    | sed 's/[[:space:]]*=$//' | LC_ALL=C sort -u
}

layer_declares_var() {
  grep -hqE "^variable[[:space:]]+\"$1\"[[:space:]]*\{" "${TF_FILES[@]}" 2>/dev/null
}

# Does the layer declare `zones` with no default, i.e. must it be passed?
layer_requires_zones() {
  awk '
    /^variable[[:space:]]+"zones"[[:space:]]*\{/  { inside = 1; found = 1; next }
    inside && /^\}/                               { inside = 0 }
    inside && /^[[:space:]]+default[[:space:]]*=/ { has_default = 1 }
    END { exit !(found && !has_default) }
  ' "${TF_FILES[@]}" 2>/dev/null
}

# variable => the selected file that assigns it, to catch a second assignment.
declare -A OWNER=()
clashes=()

for varfile in "${CANDIDATES[@]}"; do
  # `*.local.tfvars` is an operator's gitignored override and must never be
  # picked up by a pipeline run.
  case "$(basename "$varfile")" in *.local.tfvars) continue ;; esac

  mapfile -t assigned < <(tfvars_assignments "$varfile")
  # A comments-only file would match every layer; leave it off the command line.
  [[ ${#assigned[@]} -eq 0 ]] && continue

  declared=0
  undeclared=0
  for v in "${assigned[@]}"; do
    if layer_declares_var "$v"; then
      declared=$((declared + 1))
    else
      undeclared=$((undeclared + 1))
    fi
  done

  if [[ $undeclared -eq 0 ]]; then
    for v in "${assigned[@]}"; do
      if [[ -n "${OWNER[$v]:-}" ]]; then
        clashes+=("$v is assigned in both ${OWNER[$v]} and $varfile")
      else
        OWNER[$v]="$varfile"
      fi
    done
    echo "-var-file=$(realpath --relative-to="$LAYER_DIR" "$varfile")"
  elif [[ $declared -gt 0 ]]; then
    echo "ERROR: $varfile assigns variables from more than one layer." >&2
    echo "       $(basename "$LAYER_DIR") declares $declared of ${#assigned[@]}: ${assigned[*]}" >&2
    echo "       Split it so each file's variables belong to a single layer." >&2
    exit 1
  fi
done

if [[ -z "${OWNER[zones]:-}" ]] && layer_requires_zones; then
  echo "-var=zones={}"
fi

# A layer that declares `folder_scope` is told which folder it runs from, so a
# check meant for the account folder (logpush's required account datasets) can
# skip environment folders. Only the pipeline sets it.
if layer_declares_var folder_scope; then
  if [[ -n "${OWNER[folder_scope]:-}" ]]; then
    clashes+=("folder_scope is set by the pipeline and must not be assigned in ${OWNER[folder_scope]}")
  fi
  echo "-var=folder_scope=$SCOPE_NAME"
fi

if [[ ${#clashes[@]} -gt 0 ]]; then
  for c in "${clashes[@]}"; do
    echo "ERROR: $c, both passed to $(basename "$LAYER_DIR")." >&2
  done
  echo "       Terraform keeps only the last one. Assign each variable in one file." >&2
  exit 1
fi
