#!/usr/bin/env bash

# tf-matrix.sh - work out which {account, scope, layer} runs a change actually affects.
#
# A scope is where a layer's config lives:
#   platform   the account folder itself, deployment/accounts/<account>/
#   <env>      an environment folder inside it, deployment/accounts/<account>/<env>/
#
# A layer runs in a scope only if that folder holds a <layer>.tfvars. Each run
# has its own state, so prod, dev and test never share one. Every subfolder of
# an account is an environment; there is no list of them to maintain.
#
# A layer that owns an account-wide singleton says so in its own scope.tf,
# read through layer-scope.sh:
#   "platform"  account folder only. Its tfvars in an environment folder fails the run.
#   "single"    any one folder of an account. Its tfvars in two folders fails the run.
# Either way, two states would otherwise fight over one object.
#
# Reads from the environment:
#   BASE_SHA      commit to diff from. Empty => treat everything as affected.
#   HEAD_SHA      commit to diff to (default HEAD).
#   FORCE_ALL     "true" => every run, ignore the diff.
#   ONLY_ACCOUNT  account name, or "all".
#   ONLY_SCOPE    "platform", an environment folder name, or "all".
#   ONLY_LAYER    layer name, or "all".
#
# Writes to $GITHUB_OUTPUT (and stdout):
#   matrix       [{"account":"account_a","scope":"prod","layer":"zones","target":"account_a-prod"}, ...]
#                `target` is what GitHub Environment, artifact and concurrency
#                names are built from: <account> for the platform scope,
#                <account>-<env> for an environment.
#   apply_order  [["account_governance"],["zones"],["load_balancing","waf"]]
#   tier_count   number of tiers in apply_order
#   tier0        the subset of `matrix` whose layer is in tier 0
#   tier1        the subset of `matrix` whose layer is in tier 1
#   tier2        the subset of `matrix` whose layer is in tier 2
#   tier0_any    "true" | "false" - whether tier0 is non-empty
#   tier1_any    "true" | "false"
#   tier2_any    "true" | "false"
#   any          "true" | "false"
#
# `matrix` drives the plan workflows (one job per run, all in parallel).
#
# The tier outputs drive terraform-apply.yml. Layer directories are NOT
# numbered, so order is never taken from their names.
#
# The one ordering that is NOT derivable from the source - account-level
# permissions and resource-group scoping going out ahead of everything that is
# evaluated against them - is declared by the layer itself, as an `apply_tier`
# local in its own tier.tf.
#
# apply_order is a list of tiers. Walk tiers in order; everything inside one tier
# is independent and may run concurrently.
#
# Accounts, environments and layers are discovered from the directory tree, and
# every mapping below is derived from the Terraform source, so adding any of
# them needs no edit here.

set -euo pipefail

LAYERS_DIR="deployment/layers"
ACCOUNTS_DIR="deployment/accounts"

# The tier numbers a layer's tier.tf may declare. These are the 1-based numbers
# the READMEs and the apply workflow's job names use, not the 0-based indices
# apply_order is emitted with. MAX_TIER must stay equal to the number of
# plan/apply stage pairs terraform-apply.yml defines.
MIN_TIER=1
MAX_TIER=3

BASE_SHA="${BASE_SHA:-}"
HEAD_SHA="${HEAD_SHA:-HEAD}"
FORCE_ALL="${FORCE_ALL:-false}"
ONLY_ACCOUNT="${ONLY_ACCOUNT:-all}"
ONLY_SCOPE="${ONLY_SCOPE:-all}"
ONLY_LAYER="${ONLY_LAYER:-all}"

PLATFORM_SCOPE="platform"

list_subdirs() { find "$1" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | LC_ALL=C sort; }

mapfile -t ALL_LAYERS   < <(list_subdirs "$LAYERS_DIR")
mapfile -t ALL_ACCOUNTS < <(list_subdirs "$ACCOUNTS_DIR")

[[ ${#ALL_LAYERS[@]}   -gt 0 ]] || { echo "no layers found under $LAYERS_DIR" >&2; exit 1; }
[[ ${#ALL_ACCOUNTS[@]} -gt 0 ]] || { echo "no accounts found under $ACCOUNTS_DIR" >&2; exit 1; }

# Scopes. Every subfolder of an account is an environment. Its name ends up in
# GitHub Environment names, artifact names and the state key, so it is held to
# lowercase letters, digits and underscores.
scope_dir() { # <account> <scope>
  if [[ "$2" == "$PLATFORM_SCOPE" ]]; then echo "$ACCOUNTS_DIR/$1"; else echo "$ACCOUNTS_DIR/$1/$2"; fi
}
account_scopes() { echo "$PLATFORM_SCOPE"; list_subdirs "$ACCOUNTS_DIR/$1"; }
# The name GitHub Environments, artifacts and concurrency groups are built from.
scope_target() { # <account> <scope>
  if [[ "$2" == "$PLATFORM_SCOPE" ]]; then echo "$1"; else echo "$1-$2"; fi
}

in_list() { local n="$1"; shift; local i; for i in "$@"; do [[ "$i" == "$n" ]] && return 0; done; return 1; }

declare -A SEEN_SCOPE=()
# target => "<account> / <scope>" that claimed it. Account `yourorg-prod` and
# environment `prod` of account `yourorg` would both be `yourorg-prod`, sharing one
# GitHub Environment (and its token and reviewers), artifact names and lock.
declare -A TARGET_OWNER=()
claim_target() { # <account> <scope>
  local target; target="$(scope_target "$1" "$2")"
  if [[ -n "${TARGET_OWNER[$target]:-}" ]]; then
    echo "ERROR: $1 / $2 and ${TARGET_OWNER[$target]} both make the name '$target'." >&2
    echo "       They would share GitHub Environments, tokens and approvals. Rename one folder." >&2
    exit 1
  fi
  TARGET_OWNER["$target"]="$1 / $2"
}
for account in "${ALL_ACCOUNTS[@]}"; do claim_target "$account" "$PLATFORM_SCOPE"; done
for account in "${ALL_ACCOUNTS[@]}"; do
  while read -r env; do
    [[ -n "$env" ]] || continue
    # The same rule _terraform-run.yml holds its scope input to.
    if [[ ! "$env" =~ ^[a-z0-9][a-z0-9_]*$ || "$env" == "$PLATFORM_SCOPE" || "$env" == "all" ]]; then
      echo "ERROR: $ACCOUNTS_DIR/$account/$env is not a valid environment folder name." >&2
      echo "       Use lowercase letters, digits and underscores; 'platform' and 'all' are reserved." >&2
      exit 1
    fi
    SEEN_SCOPE["$env"]=1
    claim_target "$account" "$env"
  done < <(list_subdirs "$ACCOUNTS_DIR/$account")
done
ALL_SCOPES=("$PLATFORM_SCOPE")
if [[ ${#SEEN_SCOPE[@]} -gt 0 ]]; then
  mapfile -t -O 1 ALL_SCOPES < <(printf '%s\n' "${!SEEN_SCOPE[@]}" | LC_ALL=C sort)
fi

# Apply the operator's explicit narrowing (workflow_dispatch inputs).

# Validated in the parent shell: inside the process substitution below a
# failure would only exit the subshell, and a typo'd input would silently
# select nothing.
validate_choice() { # <wanted> <label> <candidates...>
  local wanted="$1" label="$2"; shift 2
  [[ "$wanted" == "all" ]] && return 0
  in_list "$wanted" "$@" && return 0
  echo "::error::unknown $label '$wanted'. Valid values: all $*" >&2
  return 1
}
validate_choice "$ONLY_LAYER"   layer   "${ALL_LAYERS[@]}"
validate_choice "$ONLY_ACCOUNT" account "${ALL_ACCOUNTS[@]}"
validate_choice "$ONLY_SCOPE"   environment "${ALL_SCOPES[@]}"
# Each is valid alone, but an account without that environment would select
# nothing and go green having done nothing - the same trap as a typo.
if [[ "$ONLY_ACCOUNT" != "all" && "$ONLY_SCOPE" != "all" && "$ONLY_SCOPE" != "$PLATFORM_SCOPE" \
      && ! -d "$ACCOUNTS_DIR/$ONLY_ACCOUNT/$ONLY_SCOPE" ]]; then
  echo "::error::account '$ONLY_ACCOUNT' has no environment '$ONLY_SCOPE'. Its environments:" \
       "$PLATFORM_SCOPE $(list_subdirs "$ACCOUNTS_DIR/$ONLY_ACCOUNT" | tr '\n' ' ')" >&2
  exit 1
fi

select_from() { # <wanted> <label> <candidates...> - pre-validated above
  local wanted="$1"; shift 1
  if [[ "$wanted" == "all" ]]; then printf '%s\n' "$@"; else echo "$wanted"; fi
}

mapfile -t LAYERS   < <(select_from "$ONLY_LAYER"   "${ALL_LAYERS[@]}")
mapfile -t ACCOUNTS < <(select_from "$ONLY_ACCOUNT" "${ALL_ACCOUNTS[@]}")
mapfile -t SCOPES   < <(select_from "$ONLY_SCOPE"   "${ALL_SCOPES[@]}")

# Predicates read straight out of the Terraform source.

layer_declares_var() {
  grep -rhqE "^variable[[:space:]]+\"$2\"[[:space:]]*\{" "$LAYERS_DIR/$1"/*.tf 2>/dev/null
}

# Does <layer> create zones, i.e. call the zone_base module? Such a layer must
# apply before any layer that resolves a zone by lookup.
# Matches every source style a layer can use for it: a Registry address
# (".../lz-zone-base/cloudflare"), a per-module repository
# ("...terraform-cloudflare-lz-zone-base.git?ref=") or a monorepo subdirectory
# (".../zone_base" or "//zone_base?ref=").
layer_creates_zones() {
  grep -rhqE '^[[:space:]]*source[[:space:]]*=.*(/zone_base["?]|lz-zone-base[/.])' "$LAYERS_DIR/$1"/*.tf 2>/dev/null
}

# Does <layer> resolve a zone with a data source rather than creating it? That
# read fails at plan time until the zone exists, which is the whole dependency.
layer_looks_up_zones() {
  grep -rhqE '^[[:space:]]*data[[:space:]]+"cloudflare_zone"' "$LAYERS_DIR/$1"/*.tf 2>/dev/null
}

layer_active() { # <account> <scope> <layer>
  [[ -f "$(scope_dir "$1" "$2")/$3.tfvars" ]]
}

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Validated before anything is selected, so a bad declaration or a misplaced
# file fails the run instead of quietly planning a second copy of a singleton.
for layer in "${ALL_LAYERS[@]}"; do
  stray="$(grep -lE '^[[:space:]]*deployment_scope[[:space:]]*=' "$LAYERS_DIR/$layer"/*.tf 2>/dev/null \
    | grep -v '/scope\.tf$' || true)"
  [[ -z "$stray" ]] || {
    echo "ERROR: '$layer' sets deployment_scope in $stray." >&2
    echo "       Only $LAYERS_DIR/$layer/scope.tf is read. Move the local there." >&2
    exit 1
  }
  [[ -f "$LAYERS_DIR/$layer/scope.tf" ]] || continue

  # Fails, with its own message, on a value it does not know.
  declared_scope="$(bash "$SCRIPT_DIR/layer-scope.sh" "$LAYERS_DIR/$layer")" || exit 1

  case "$declared_scope" in
    platform)
      misplaced=()
      for account in "${ALL_ACCOUNTS[@]}"; do
        while read -r env; do
          [[ -n "$env" ]] || continue
          [[ -f "$ACCOUNTS_DIR/$account/$env/$layer.tfvars" ]] && misplaced+=("$ACCOUNTS_DIR/$account/$env/$layer.tfvars")
        done < <(list_subdirs "$ACCOUNTS_DIR/$account")
      done
      if [[ ${#misplaced[@]} -gt 0 ]]; then
        echo "ERROR: '$layer' is platform-only (see $LAYERS_DIR/$layer/scope.tf), but found:" >&2
        printf '         %s\n' "${misplaced[@]}" >&2
        echo "       It manages account-wide settings, so it has one state per account." >&2
        echo "       Move the file to the account folder." >&2
        exit 1
      fi
      ;;
    single)
      clash=0
      for account in "${ALL_ACCOUNTS[@]}"; do
        holders=()
        while read -r sc; do
          [[ -n "$sc" ]] || continue
          f="$(scope_dir "$account" "$sc")/$layer.tfvars"
          [[ -f "$f" ]] && holders+=("$f")
        done < <(account_scopes "$account")
        if [[ ${#holders[@]} -gt 1 ]]; then
          echo "ERROR: '$layer' may run in one folder per account (see $LAYERS_DIR/$layer/scope.tf), but $account has:" >&2
          printf '         %s\n' "${holders[@]}" >&2
          clash=1
        fi
      done
      if [[ $clash -eq 1 ]]; then
        echo "       It owns an account-wide object, so two states would overwrite each other." >&2
        echo "       Merge the files into one folder." >&2
        exit 1
      fi
      ;;
  esac
done

# A layer's self-declared apply tier
layer_declared_tier() {
  local f="$LAYERS_DIR/$1/tier.tf" n
  [[ -f "$f" ]] || return 0
  # `|| true`: a tier.tf with no assignment is reported below, not by pipefail.
  n="$(grep -oE '^[[:space:]]*apply_tier[[:space:]]*=[[:space:]]*[0-9]+' "$f" \
    | grep -oE '[0-9]+$' | head -n1 || true)"
  [[ -n "$n" ]] || return 0
  echo "$((10#$n))"
}

tfvars_assignments() {
  grep -oE '^[a-zA-Z_][a-zA-Z0-9_]*[[:space:]]*=' "$1" 2>/dev/null \
    | sed 's/[[:space:]]*=$//' | LC_ALL=C sort -u
}

# Accumulate affected pairs.
# Assigned empty explicitly: under `set -u`, a declared-but-never-assigned
# associative array counts as unbound, so `${#PAIRS[@]}` would abort the script
# on the "nothing changed" path.
declare -A PAIRS=()

add_pair() { # <account> <scope> <layer> - only if selected and the layer runs there
  in_list "$1" "${ACCOUNTS[@]}" || return 0
  in_list "$2" "${SCOPES[@]}"   || return 0
  in_list "$3" "${LAYERS[@]}"   || return 0
  layer_active "$1" "$2" "$3"   || return 0
  PAIRS["$1|$2|$3"]=1
}
add_scope_everywhere() { # <account> <scope> - every layer that runs in it
  local l; for l in "${LAYERS[@]}"; do add_pair "$1" "$2" "$l"; done
}
add_account_everywhere() { # <account> - every scope, every layer
  local sc
  while read -r sc; do add_scope_everywhere "$1" "$sc"; done < <(account_scopes "$1")
}
add_layer_everywhere() { # <layer> - every account, every scope
  local a sc
  for a in "${ACCOUNTS[@]}"; do
    while read -r sc; do add_pair "$a" "$sc" "$1"; done < <(account_scopes "$a")
  done
}
add_everything() { local a; for a in "${ACCOUNTS[@]}"; do add_account_everywhere "$a"; done; }

REASONS=()
note() { REASONS+=("$1"); }

if [[ "$FORCE_ALL" == "true" ]]; then
  note "FORCE_ALL set - selecting every run the tree defines."
  add_everything
elif [[ -z "${CHANGED_FILES:-}" ]] && { [[ -z "$BASE_SHA" ]] || ! git cat-file -e "${BASE_SHA}^{commit}" 2>/dev/null; }; then
  # No usable base (first push to a branch, force push, or a manual run without
  # one). Fail safe by planning everything rather than silently planning nothing.
  note "No usable base commit ('${BASE_SHA:-none}') - selecting every run."
  add_everything
else
  if [[ -n "${CHANGED_FILES:-}" ]]; then
    # Explicit file list, newline separated. Used by ci.yml to self-test this
    # mapping without needing two commits to diff.
    mapfile -t CHANGED <<<"$CHANGED_FILES"
    note "Changed files supplied explicitly: ${#CHANGED[@]}"
  else
    # --no-renames: a moved file is a delete plus an add here. Rename detection
    # would list only the new path, so moving waf.tfvars into prod/ would never
    # report that the platform scope's waf state was left behind.
    mapfile -t CHANGED < <(git diff --no-renames --name-only "$BASE_SHA" "$HEAD_SHA" -- || true)
    note "Changed files between ${BASE_SHA:0:8} and ${HEAD_SHA:0:8}: ${#CHANGED[@]}"
  fi

  for f in "${CHANGED[@]}"; do
    case "$f" in
      # Pipeline definitions and the lint config affect how every pair is
      # evaluated, so a change to them re-plans the fleet.
      .github/workflows/*|.github/scripts/*|.tflint.hcl|.gitignore)
        note "$f -> global (pipeline/lint config)"
        add_everything
        ;;

      "$LAYERS_DIR"/*)
        layer="$(cut -d/ -f3 <<<"$f")"
        if in_list "$layer" "${ALL_LAYERS[@]}"; then
          note "$f -> layer $layer, everywhere it runs"
          add_layer_everywhere "$layer"
        fi
        ;;

      "$ACCOUNTS_DIR"/*.tfvars)
        # <accounts>/<account>/<file> is the platform scope,
        # <accounts>/<account>/<env>/<file> an environment.
        IFS=/ read -r -a parts <<<"${f#"$ACCOUNTS_DIR"/}"
        account="${parts[0]}"
        case "${#parts[@]}" in
          2) scope="$PLATFORM_SCOPE" ;;
          3) scope="${parts[1]}" ;;
          *) continue ;;
        esac
        in_list "$account" "${ALL_ACCOUNTS[@]}" || continue
        base="$(basename "$f")"
        case "$base" in *.local.tfvars) continue ;; esac

        # account.tfvars is inherited by every environment of the account.
        if [[ "$scope" == "$PLATFORM_SCOPE" && "$base" == "account.tfvars" ]]; then
          note "$f -> every scope of $account (inherited)"
          add_account_everywhere "$account"
          continue
        fi

        if [[ ! -f "$f" ]]; then
          # Deleted at HEAD: we cannot read which variables it owned, so treat
          # the whole scope as affected. If it was a <layer>.tfvars, that layer
          # no longer runs here and nothing plans its state again.
          note "$f -> deleted, selecting all layers for $account / $scope"
          if in_list "${base%.tfvars}" "${ALL_LAYERS[@]}"; then
            msg="${base%.tfvars} no longer runs for $account / $scope. Whatever its state holds stays at Cloudflare, unmanaged."
            note "WARNING: $msg"
            echo "::warning::$msg" >&2
          fi
          add_scope_everywhere "$account" "$scope"
          continue
        fi

        mapfile -t assigned < <(tfvars_assignments "$f")
        if [[ ${#assigned[@]} -eq 0 ]]; then
          note "$f -> comments only, selecting all layers for $account / $scope"
          add_scope_everywhere "$account" "$scope"
          continue
        fi
        for layer in "${ALL_LAYERS[@]}"; do
          all_declared=true
          for v in "${assigned[@]}"; do
            layer_declares_var "$layer" "$v" || { all_declared=false; break; }
          done
          if [[ "$all_declared" == true ]] && layer_active "$account" "$scope" "$layer"; then
            note "$f -> $layer / $account / $scope (declares: ${assigned[*]})"
            add_pair "$account" "$scope" "$layer"
          fi
        done
        ;;

      *)
        # Docs, READMEs, anything outside the Terraform tree: no infrastructure
        # impact, so nothing is planned for it.
        ;;
    esac
  done
fi

# ---------------------------------------------------------------------------
# Emit.
# ---------------------------------------------------------------------------
if [[ ${#PAIRS[@]} -eq 0 ]]; then
  matrix='[]'
else
  matrix="$(printf '%s\n' "${!PAIRS[@]}" | LC_ALL=C sort \
    | jq -R -c --arg platform "$PLATFORM_SCOPE" 'split("|")
        | {account: .[0], scope: .[1], layer: .[2],
           target: (if .[1] == $platform then .[0] else "\(.[0])-\(.[1])" end)}' \
    | jq -s -c '.')"
fi

# ---------------------------------------------------------------------------
# Apply order, derived from the source rather than from directory names.
# ---------------------------------------------------------------------------
# Tier 1: account-wide permission and scoping changes that every later layer's
#         token is evaluated against. Declared, never derived - nothing in the
#         Terraform graph expresses an authorisation dependency.
# Tier 2: layers with no upstream dependency - they create zones, or touch no
#         zone at all.
# Tier 3: layers that resolve a zone through a data source, so they cannot plan
#         until a tier-2 layer has created it.
#
# A layer that both creates and looks up zones is tier 2: it satisfies its own
# dependency within one state.
#
# A layer the derivation cannot place declares its own tier in tier.tf, and that
# declaration wins. Every declaration is validated before any of them is used.
for layer in "${ALL_LAYERS[@]}"; do
  # `apply_tier` outside tier.tf would look declared but be silently ignored.
  stray="$(grep -lE '^[[:space:]]*apply_tier[[:space:]]*=' "$LAYERS_DIR/$layer"/*.tf 2>/dev/null \
    | grep -v '/tier\.tf$' || true)"
  [[ -z "$stray" ]] || {
    echo "ERROR: '$layer' sets apply_tier in $stray." >&2
    echo "       Only $LAYERS_DIR/$layer/tier.tf is read. Move the local there." >&2
    exit 1
  }

  [[ -f "$LAYERS_DIR/$layer/tier.tf" ]] || continue

  declared="$(layer_declared_tier "$layer")"
  [[ -n "$declared" ]] || {
    echo "ERROR: $LAYERS_DIR/$layer/tier.tf declares no 'apply_tier = <n>'." >&2
    echo "       Give it one, or delete the file and let the tier be derived." >&2
    exit 1
  }

  if (( declared < MIN_TIER || declared > MAX_TIER )); then
    echo "ERROR: $LAYERS_DIR/$layer/tier.tf sets apply_tier = $declared." >&2
    echo "       Valid tiers are $MIN_TIER to $MAX_TIER; terraform-apply.yml defines no others." >&2
    exit 1
  fi

  # A layer that creates zones cannot be put behind the tier that waits for
  # zones to exist, because it would be waiting for itself.
  if (( declared > 2 )) && layer_creates_zones "$layer"; then
    echo "ERROR: $LAYERS_DIR/$layer/tier.tf puts '$layer' in tier $declared, but that layer" >&2
    echo "       calls the zone_base module - it creates the zones that tier waits for." >&2
    exit 1
  fi
done

TIER0=(); TIER1=(); TIER2=()
for layer in "${ALL_LAYERS[@]}"; do
  declared="$(layer_declared_tier "$layer")"
  if [[ -n "$declared" ]]; then
    case "$declared" in
      1) TIER0+=("$layer") ;;
      2) TIER1+=("$layer") ;;
      3) TIER2+=("$layer") ;;
    esac
  elif layer_creates_zones "$layer"; then
    TIER1+=("$layer")
  elif layer_looks_up_zones "$layer"; then
    TIER2+=("$layer")
  else
    TIER1+=("$layer")
  fi
done

if [[ ${#TIER2[@]} -gt 0 && ${#TIER1[@]} -eq 0 ]]; then
  echo "ERROR: layers are in apply tier 3 (${TIER2[*]}) but no layer creates a zone." >&2
  echo "       Expected exactly one layer to call the zone_base module." >&2
  exit 1
fi

tier_json() { # <items...> -> JSON array, empty-safe
  [[ $# -eq 0 ]] && { echo '[]'; return; }
  printf '%s\n' "$@" | LC_ALL=C sort | jq -R -c '.' | jq -s -c '.'
}
apply_order="$(jq -c -n \
  --argjson t0 "$(tier_json "${TIER0[@]}")" \
  --argjson t1 "$(tier_json "${TIER1[@]}")" \
  --argjson t2 "$(tier_json "${TIER2[@]}")" \
  '[$t0, $t1, $t2]')"

any=true
[[ "$matrix" == "[]" ]] && any=false

# A job graph is static YAML, so terraform-apply.yml declares one plan+apply
# stage pair per tier. tier_count lets it fail loudly if the derived graph ever
# grows deeper than the stages it defines.
tier_matrix() { # <tier layers...> -> pairs from $matrix whose layer is in the tier
  jq -c -n --argjson m "$matrix" --argjson ls "$(tier_json "$@")" \
    '[$m[] | select(.layer as $l | $ls | index($l))]'
}
tier0="$(tier_matrix "${TIER0[@]}")"
tier1="$(tier_matrix "${TIER1[@]}")"
tier2="$(tier_matrix "${TIER2[@]}")"
tier_count="$(jq -r 'length' <<<"$apply_order")"

emit_bool() { [[ "$1" == "[]" ]] && echo false || echo true; }

if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  {
    echo "matrix=$matrix"
    echo "apply_order=$apply_order"
    echo "tier_count=$tier_count"
    echo "tier0=$tier0"
    echo "tier1=$tier1"
    echo "tier2=$tier2"
    echo "tier0_any=$(emit_bool "$tier0")"
    echo "tier1_any=$(emit_bool "$tier1")"
    echo "tier2_any=$(emit_bool "$tier2")"
    echo "any=$any"
  } >>"$GITHUB_OUTPUT"
fi

if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
  {
    echo "### Selected runs"
    echo
    if [[ "$any" == false ]]; then
      echo "_None - no Terraform-affecting files changed._"
    else
      echo "| Account | Scope | Layer |"
      echo "|---|---|---|"
      jq -r '.[] | "| \(.account) | \(.scope) | \(.layer) |"' <<<"$matrix"
    fi
    echo
    echo "Apply order (tiers run in sequence, layers within a tier in parallel):"
    echo
    jq -r 'to_entries[] | "\(.key + 1). \(if (.value | length) == 0 then "_(empty - stage skipped)_" else (.value | join(", ")) end)"' <<<"$apply_order"
    echo
    echo "<details><summary>How this was decided</summary>"
    echo
    printf '%s\n' "${REASONS[@]}" | sed 's/^/- /'
    echo
    echo "</details>"
  } >>"$GITHUB_STEP_SUMMARY"
fi

printf '%s\n' "${REASONS[@]}" >&2
echo "matrix=$matrix"
echo "apply_order=$apply_order"
echo "tier_count=$tier_count"
echo "tier0=$tier0"
echo "tier1=$tier1"
echo "tier2=$tier2"
echo "any=$any"
