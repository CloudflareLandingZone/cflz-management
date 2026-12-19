#!/usr/bin/env bash

# tf-state-bucket.sh - which R2 bucket holds the state of one scope.
#
# Two layouts, chosen by which repository variable is set:
#
#   TF_BACKEND_BUCKET_PREFIX  a bucket per scope, named
#                             <prefix>-<account>-<scope> (scope is "platform" or
#                             an environment folder). Each bucket has its own R2
#                             keys, held as secrets of that scope's GitHub
#                             Environments, so a dev job holds nothing that can
#                             read prod's state.
#   TF_BACKEND_BUCKET         one bucket for every scope, read with one pair of
#                             repository-level R2 keys. Scopes are then kept
#                             apart by state key only.
#
# The per-scope name is derived here, never configured per environment: a
# variable mis-set, or missing and falling back to a repository value, would
# silently point a job at another scope's bucket.
#
# The state key inside the bucket is the same in both layouts
# (<account>/<layer>.tfstate, <account>/<env>/<layer>.tfstate), so moving from
# one layout to the other is a copy.
#
# Usage:
#   tf-state-bucket.sh name <account> <scope>   print the bucket for one scope
#   tf-state-bucket.sh check                    validate the configuration for
#                                               the whole account tree
#
# Reads from the environment:
#   TF_BACKEND_BUCKET, TF_BACKEND_BUCKET_PREFIX   the repository variables.
#   REPO_LEVEL_R2_KEY   check only. "true" when a job with NO environment can see
#                       R2_ACCESS_KEY_ID or R2_SECRET_ACCESS_KEY, which means the
#                       secret is repository- or organisation-level.

set -euo pipefail

ACCOUNTS_DIR="deployment/accounts"
BUCKET="${TF_BACKEND_BUCKET:-}"
PREFIX="${TF_BACKEND_BUCKET_PREFIX:-}"

# R2 bucket names: lowercase letters, digits and hyphens, 3 to 63 characters,
# starting and ending with a letter or digit.
MAX_LEN=63

fail() { echo "::error::$*" >&2; exit 1; }

mode() {
  if [[ -n "$BUCKET" && -n "$PREFIX" ]]; then
    fail "both TF_BACKEND_BUCKET and TF_BACKEND_BUCKET_PREFIX are set. Keep one:" \
         "TF_BACKEND_BUCKET_PREFIX for a bucket per scope, TF_BACKEND_BUCKET for one shared bucket."
  fi
  if [[ -z "$BUCKET" && -z "$PREFIX" ]]; then
    fail "missing variable TF_BACKEND_BUCKET_PREFIX (a state bucket per scope) or" \
         "TF_BACKEND_BUCKET (one shared bucket). See .github/workflows/README.md#remote-state."
  fi
  if [[ -n "$PREFIX" ]]; then echo scoped; else echo shared; fi
}

# Folder names allow underscores (and, for accounts, dots and capitals), bucket
# names do not.
slug() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//'; }

scoped_name() { # <account> <scope>
  local name
  name="$(slug "$PREFIX")-$(slug "$1")-$(slug "$2")"
  if [[ ! "$name" =~ ^[a-z0-9][a-z0-9-]*[a-z0-9]$ || ${#name} -gt $MAX_LEN ]]; then
    fail "state bucket name '$name' for $1 / $2 is not a valid R2 bucket name" \
         "(lowercase letters, digits and hyphens, at most $MAX_LEN characters). Shorten TF_BACKEND_BUCKET_PREFIX."
  fi
  echo "$name"
}

list_subdirs() { find "$1" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | LC_ALL=C sort; }

case "${1:-}" in
  name)
    [[ $# -eq 3 ]] || { echo "usage: $0 name <account> <scope>" >&2; exit 2; }
    m="$(mode)"
    if [[ "$m" == "scoped" ]]; then scoped_name "$2" "$3"; else echo "$BUCKET"; fi
    ;;

  check)
    m="$(mode)"

    # Every scope that runs at least one layer, as "<account> <scope>".
    scopes=()
    for account in $(list_subdirs "$ACCOUNTS_DIR"); do
      for scope in platform $(list_subdirs "$ACCOUNTS_DIR/$account"); do
        dir="$ACCOUNTS_DIR/$account"
        [[ "$scope" == "platform" ]] || dir="$dir/$scope"
        for f in "$dir"/*.tfvars; do
          # account.tfvars alone is not a layer running there.
          if [[ -f "$f" && "$(basename "$f")" != "account.tfvars" ]]; then
            scopes+=("$account $scope")
            break
          fi
        done
      done
    done

    if [[ "$m" == "shared" ]]; then
      echo "state backend: one shared bucket ($BUCKET) for ${#scopes[@]} scope(s)"
      if [[ ${#scopes[@]} -gt 1 ]]; then
        echo "::warning title=State is not isolated between scopes::${#scopes[@]} scopes share the bucket '$BUCKET' and one pair of R2 keys, so every job can read and overwrite every scope's state, and state holds secrets in plain text. Set TF_BACKEND_BUCKET_PREFIX for a bucket and keys per scope - see .github/workflows/README.md#remote-state."
      fi
      exit 0
    fi

    # A repository- or organisation-level R2 key silently stands in for any
    # scope whose keys were never set, giving every scope the same access.
    # Refused, not warned: no run would show it.
    if [[ "${REPO_LEVEL_R2_KEY:-false}" == "true" ]]; then
      fail "TF_BACKEND_BUCKET_PREFIX is set, but R2_ACCESS_KEY_ID or R2_SECRET_ACCESS_KEY exists as a" \
           "repository or organisation secret. With a state bucket per scope the keys are environment" \
           "secrets only. Delete the repository-level ones: gh secret delete R2_ACCESS_KEY_ID; gh secret delete R2_SECRET_ACCESS_KEY"
    fi

    # Two scopes that slug to one name would share a bucket and its keys.
    declare -A owner=()
    for entry in "${scopes[@]}"; do
      read -r account scope <<<"$entry"
      name="$(scoped_name "$account" "$scope")"
      if [[ -n "${owner[$name]:-}" ]]; then
        fail "$account / $scope and ${owner[$name]} both make the state bucket name '$name'." \
             "They would share a bucket and its keys. Rename one folder."
      fi
      owner["$name"]="$account / $scope"
      printf 'state bucket: %-40s %s / %s\n' "$name" "$account" "$scope"
    done
    ;;

  *)
    echo "usage: $0 name <account> <scope> | check" >&2
    exit 2
    ;;
esac
