#!/usr/bin/env bash

# bootstrap-environments.sh - create the GitHub Environments the apply pipeline
# expects, with required reviewers and a main-only deployment branch policy.
#
# First-time setup, and re-run whenever a layer, an account or an environment
# folder is added, or a <layer>.tfvars lands in a folder that had none. Run it by
# hand; a workflow that can create its own approval gates is not an approval gate.
#
# Environment names are DERIVED by the workflows, not free text. A "scope" is the
# account folder itself (platform) or an environment folder inside it (prod,
# dev, test, ...), and <target> is <account> for the platform scope and
# <account>-<env> for an environment:
#   <target>-plan            read-only token, no gate. Created by hand, and left
#                            alone here - it must run on PR branches.
#   <target>-<layer>-apply   one per layer that runs in that scope, created
#                            here, each gated. A layer runs in a scope only
#                            where its <layer>.tfvars sits, so only those get
#                            an environment.
#   <account>-tags-apply     the resource-tags job in terraform-apply.yml. Not
#                            a layer, but it holds a token, so it is created
#                            here with the same main-only branch policy - and
#                            no reviewers. One per account, covering every
#                            scope. See STAGE_ENVS below.
#
# Accounts, environments and layers are read out of the working tree.
#
# Different reviewers per environment: run it once per scope, e.g.
#   ONLY_SCOPE=prod REVIEWER_TEAMS="cf-admins"  bash .github/scripts/bootstrap-environments.sh
#   ONLY_SCOPE=dev  REVIEWER_TEAMS="developers" bash .github/scripts/bootstrap-environments.sh
# See .github/workflows/README.md for the token scope each environment needs.
#
# Requires gh, authenticated with `repo` scope. No jq: it is often run by hand on
# Windows, so it uses gh's built-in --jq.
#
# Idempotent - a re-run updates the existing environments in place.
#
# Reads from the environment:
#   REPO                 owner/name. Defaults to the origin remote.
#   REVIEWER_USERS       space-separated usernames. One of these two is required,
#                        unless ONLY_LAYER names an ungated stage environment.
#   REVIEWER_TEAMS       space-separated team slugs in the repo's org.
#   PREVENT_SELF_REVIEW  true|false - see below.
#   WAIT_TIMER           minutes before the approval prompt is offered. 0 = at once.
#   DEPLOY_BRANCH        the only branch allowed to deploy. Default main.
#   ONLY_SCOPE           restrict to "platform" or one environment folder name.
#   ONLY_LAYER           restrict to one layer, for adding a single environment.
#   DRY_RUN              1 = print what would change, touch nothing.
#
# Does NOT set CLOUDFLARE_API_TOKEN: each environment needs a DIFFERENT one, and
# a token passed in would land in shell history. It prints the commands to set
# them at the end.

set -euo pipefail

REVIEWER_USERS="${REVIEWER_USERS:-}"
REVIEWER_TEAMS="${REVIEWER_TEAMS:-}"

# Whether the person who started an apply may approve it themselves. true needs
# a second reviewer: with only one, every apply deadlocks. Set false only for a
# single-operator account.
PREVENT_SELF_REVIEW="${PREVENT_SELF_REVIEW:-true}"

WAIT_TIMER="${WAIT_TIMER:-0}"
DEPLOY_BRANCH="${DEPLOY_BRANCH:-main}"
ONLY_LAYER="${ONLY_LAYER:-all}"
ONLY_SCOPE="${ONLY_SCOPE:-all}"
DRY_RUN="${DRY_RUN:-0}"

# Pipeline jobs that hold a Cloudflare token but are not a layer. Each gets one
# <account>-<name>-apply environment per account with the same main-only branch policy as a
# layer's, can be picked out with ONLY_LAYER like one, and has NO reviewers:
#
#   tags  the resource-tags job. It writes only what an approved apply output,
#         its token can only tag, and it has no plan of its own to approve.
#
# The environment still scopes the token to this job and to DEPLOY_BRANCH.
STAGE_ENVS=(tags)

is_stage_env() {
  local s
  for s in "${STAGE_ENVS[@]}"; do
    if [[ "$s" == "$1" ]]; then return 0; fi
  done
  return 1
}

command -v gh >/dev/null || { echo "::error::gh not found - https://cli.github.com/" >&2; exit 1; }

REPO_ROOT="$(git rev-parse --show-toplevel)"
REPO="${REPO:-$(git -C "$REPO_ROOT" remote get-url origin \
  | sed -E 's#(git@github\.com:|https://github\.com/)##; s#\.git$##')}"

# Both are interpolated into a JSON body below.
case "$PREVENT_SELF_REVIEW" in
  true|false) ;;
  *) echo "::error::PREVENT_SELF_REVIEW must be true or false, got '$PREVENT_SELF_REVIEW'" >&2; exit 1 ;;
esac
[[ "$WAIT_TIMER" =~ ^[0-9]+$ ]] || {
  echo "::error::WAIT_TIMER must be a whole number of minutes, got '$WAIT_TIMER'" >&2; exit 1; }

if [[ -z "$REVIEWER_USERS" && -z "$REVIEWER_TEAMS" ]] && ! is_stage_env "$ONLY_LAYER"; then
  # No default: an ungated environment looks identical in the Actions UI to a
  # gated one.
  cat >&2 <<'EOF'
::error::no reviewers given - every apply environment would be created ungated.

  REVIEWER_TEAMS="cf-admins"    bash .github/scripts/bootstrap-environments.sh
  REVIEWER_USERS="alice bob"    bash .github/scripts/bootstrap-environments.sh
EOF
  exit 1
fi

# ---------------------------------------------------------------------------
# Discover accounts and layers from the tree.
# ---------------------------------------------------------------------------
list_subdirs() { find "$1" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | LC_ALL=C sort; }

mapfile -t ACCOUNTS < <(list_subdirs "$REPO_ROOT/deployment/accounts")
mapfile -t ALL_LAYERS < <(list_subdirs "$REPO_ROOT/deployment/layers")

[[ ${#ACCOUNTS[@]}   -gt 0 ]] || { echo "::error::no accounts under deployment/accounts" >&2; exit 1; }
[[ ${#ALL_LAYERS[@]} -gt 0 ]] || { echo "::error::no layers under deployment/layers" >&2; exit 1; }

# Stage environments are selected exactly like layers from here on.
ALL_LAYERS+=("${STAGE_ENVS[@]}")

if [[ "$ONLY_LAYER" == "all" ]]; then
  LAYERS=("${ALL_LAYERS[@]}")
else
  # Validated rather than filtered silently: a typo would otherwise create
  # nothing and exit 0, which reads as success.
  printf '%s\n' "${ALL_LAYERS[@]}" | grep -qxF "$ONLY_LAYER" || {
    echo "::error::unknown layer '$ONLY_LAYER'. Valid: all ${ALL_LAYERS[*]}" >&2; exit 1; }
  LAYERS=("$ONLY_LAYER")
fi

# Where each layer may run, from its scope.tf (see layer-scope.sh). No
# environment is made for a file tf-matrix.sh would reject.
#   platform  account folder only
#   single    any one folder of an account; its environment goes wherever it sits
declare -A LAYER_SCOPE=()
for layer in "${ALL_LAYERS[@]}"; do
  is_stage_env "$layer" && continue
  LAYER_SCOPE["$layer"]="$(bash "$REPO_ROOT/.github/scripts/layer-scope.sh" "$REPO_ROOT/deployment/layers/$layer")"
done
is_platform_only() { [[ "${LAYER_SCOPE[$1]:-any}" == "platform" ]]; }

# Every {target, layer} that gets an apply environment, as "target|layer|gate".
# Same rule as tf-matrix.sh: a layer runs in a scope only where its
# <layer>.tfvars sits. Stage environments are per account, so they are listed
# once, under the platform scope.
ENVIRONMENTS=()
SCOPES_SEEN=()
MISPLACED=()
for account in "${ACCOUNTS[@]}"; do
  mapfile -t envs < <(list_subdirs "$REPO_ROOT/deployment/accounts/$account")
  # Same rule as tf-matrix.sh: the name ends up in environment names, and a
  # folder called "platform" or "all" would collide with the account's own scope.
  for env in "${envs[@]}"; do
    if [[ ! "$env" =~ ^[a-z0-9][a-z0-9_]*$ || "$env" == "platform" || "$env" == "all" ]]; then
      echo "::error::deployment/accounts/$account/$env is not a valid environment folder name." \
           "Use lowercase letters, digits and underscores; 'platform' and 'all' are reserved." >&2
      exit 1
    fi
  done
  for scope in platform "${envs[@]}"; do
    [[ -n "$scope" ]] || continue
    SCOPES_SEEN+=("$scope")
    [[ "$ONLY_SCOPE" == "all" || "$ONLY_SCOPE" == "$scope" ]] || continue
    if [[ "$scope" == "platform" ]]; then
      target="$account"; dir="$REPO_ROOT/deployment/accounts/$account"
    else
      target="$account-$scope"; dir="$REPO_ROOT/deployment/accounts/$account/$scope"
    fi
    for layer in "${LAYERS[@]}"; do
      if is_stage_env "$layer"; then
        [[ "$scope" == "platform" ]] && ENVIRONMENTS+=("$target|$layer|no reviewers")
      elif [[ -f "$dir/$layer.tfvars" ]]; then
        if [[ "$scope" != "platform" ]] && is_platform_only "$layer"; then
          MISPLACED+=("deployment/accounts/$account/$scope/$layer.tfvars")
        else
          ENVIRONMENTS+=("$target|$layer|gated")
        fi
      fi
    done
  done
done

if [[ ${#MISPLACED[@]} -gt 0 ]]; then
  echo "::error::platform-only layers (see their scope.tf) found in an environment folder:" >&2
  printf '  %s\n' "${MISPLACED[@]}" >&2
  echo "Move each to its account folder; every run fails until then." >&2
  exit 1
fi

# A single-folder layer in two folders of one account. Checked across every
# folder, not only the ONLY_SCOPE one, since the clash is between folders.
DUPLICATED=()
for account in "${ACCOUNTS[@]}"; do
  for layer in "${!LAYER_SCOPE[@]}"; do
    [[ "${LAYER_SCOPE[$layer]}" == "single" ]] || continue
    holders=()
    for f in "$REPO_ROOT/deployment/accounts/$account/$layer.tfvars" \
             "$REPO_ROOT/deployment/accounts/$account"/*/"$layer.tfvars"; do
      [[ -f "$f" ]] && holders+=("${f#"$REPO_ROOT"/}")
    done
    [[ ${#holders[@]} -le 1 ]] || DUPLICATED+=("$account / $layer: ${holders[*]}")
  done
done
if [[ ${#DUPLICATED[@]} -gt 0 ]]; then
  echo "::error::single-folder layers (see their scope.tf) found in more than one folder of an account:" >&2
  printf '  %s\n' "${DUPLICATED[@]}" >&2
  echo "Keep each in one folder; every run fails until then." >&2
  exit 1
fi
if [[ "$ONLY_SCOPE" != "all" ]]; then
  printf '%s\n' "${SCOPES_SEEN[@]}" | grep -qxF "$ONLY_SCOPE" || {
    echo "::error::unknown scope '$ONLY_SCOPE'. Valid: all $(printf '%s\n' "${SCOPES_SEEN[@]}" | LC_ALL=C sort -u | tr '\n' ' ')" >&2; exit 1; }
fi
[[ ${#ENVIRONMENTS[@]} -gt 0 ]] || {
  echo "::error::nothing to create: no <layer>.tfvars matches scope '$ONLY_SCOPE' and layer '$ONLY_LAYER'" >&2; exit 1; }

echo "Repo:     $REPO"
echo "Accounts: ${ACCOUNTS[*]}"
echo "Scope:    $ONLY_SCOPE"
echo "Layers:   ${LAYERS[*]}"
echo "Gate:     reviewers required, ${DEPLOY_BRANCH} only, prevent_self_review=${PREVENT_SELF_REVIEW}"
echo "          except ${STAGE_ENVS[*]}: ${DEPLOY_BRANCH} only, no reviewers"
echo

# A repository-level CLOUDFLARE_API_TOKEN reaches every environment without its
# own, and state-forget.yml / state-unlock.yml would then take an unconfigured
# environment (no reviewers) for a bootstrapped one, since they check "does it
# hold a token". Refused, not warned: no run would show it.
if gh api "repos/$REPO/actions/secrets/CLOUDFLARE_API_TOKEN" >/dev/null 2>&1; then
  echo "::error::$REPO has a repository-level CLOUDFLARE_API_TOKEN secret. Delete it:" \
       "each apply and plan environment holds its own." >&2
  exit 1
fi

# Likewise for state: with a bucket per scope (TF_BACKEND_BUCKET_PREFIX), a
# repository-level R2 key pair would stand in for any environment missing its
# own. The workflows refuse to run in that state too.
if gh api "repos/$REPO/actions/variables/TF_BACKEND_BUCKET_PREFIX" >/dev/null 2>&1; then
  for name in R2_ACCESS_KEY_ID R2_SECRET_ACCESS_KEY; do
    if gh api "repos/$REPO/actions/secrets/$name" >/dev/null 2>&1; then
      echo "::error::$REPO sets TF_BACKEND_BUCKET_PREFIX and also has a repository-level $name secret." \
           "Delete it: each scope's environments hold their own (bootstrap-state-backend.sh)." >&2
      exit 1
    fi
  done
fi

# ---------------------------------------------------------------------------
# Resolve reviewers to the numeric IDs the API takes.
# ---------------------------------------------------------------------------
ORG="${REPO%%/*}"
REVIEWER_ITEMS=()

for u in $REVIEWER_USERS; do
  id="$(gh api "users/$u" --jq '.id')" || { echo "::error::unknown user '$u'" >&2; exit 1; }
  echo "reviewer: user  $u ($id)"
  REVIEWER_ITEMS+=("{\"type\":\"User\",\"id\":$id}")
done

for t in $REVIEWER_TEAMS; do
  id="$(gh api "orgs/$ORG/teams/$t" --jq '.id')" || { echo "::error::unknown team '$ORG/$t'" >&2; exit 1; }
  members="$(gh api "orgs/$ORG/teams/$t/members" --jq 'length')"
  echo "reviewer: team  $t ($id, $members members)"
  # A one-member team plus prevent_self_review is the deadlock described above,
  # and it only surfaces once somebody has already queued an apply.
  if [[ "$members" -le 1 && "$PREVENT_SELF_REVIEW" == "true" ]]; then
    echo "::warning::team '$t' has $members member(s) and PREVENT_SELF_REVIEW=true." \
         "If that member starts the apply, nobody can approve it."
  fi
  REVIEWER_ITEMS+=("{\"type\":\"Team\",\"id\":$id}")
done
echo

# Only resolved numeric IDs reach the JSON, so plain joining is safe here.
reviewers_csv="$(IFS=,; echo "${REVIEWER_ITEMS[*]}")"

# ---------------------------------------------------------------------------
# Create / update.
# ---------------------------------------------------------------------------
# custom_branch_policies, not protected_branches: "protected" follows whatever
# branch protection covers at the time, not a fixed allow-list.
body="$(cat <<JSON
{
  "wait_timer": $WAIT_TIMER,
  "prevent_self_review": $PREVENT_SELF_REVIEW,
  "reviewers": [$reviewers_csv],
  "deployment_branch_policy": {
    "protected_branches": false,
    "custom_branch_policies": true
  }
}
JSON
)"

# Stage environments: the same branch policy, and an explicit empty reviewer
# list rather than an omitted one, so a re-run also clears reviewers from an
# environment that was created gated.
stage_body="$(cat <<JSON
{
  "wait_timer": 0,
  "reviewers": [],
  "deployment_branch_policy": {
    "protected_branches": false,
    "custom_branch_policies": true
  }
}
JSON
)"

created=0
updated=0
for entry in "${ENVIRONMENTS[@]}"; do
  IFS='|' read -r target layer gate <<<"$entry"
  env_name="${target}-${layer}-apply"

  env_body="$body"
  if is_stage_env "$layer"; then
    env_body="$stage_body"
  fi

  if gh api "repos/$REPO/environments/$env_name" >/dev/null 2>&1; then
    action=update; updated=$((updated + 1))
  else
    action=create; created=$((created + 1))
  fi

  if [[ "$DRY_RUN" == "1" ]]; then
    printf '%-6s %s (%s)\n' "$action" "$env_name" "$gate"
    continue
  fi

  gh api -X PUT "repos/$REPO/environments/$env_name" \
    -H 'Accept: application/vnd.github+json' \
    --input - <<<"$env_body" >/dev/null

  # The PUT above only switches custom branch policies ON - it does not populate
  # the list, and an empty list means NO branch may deploy. The list is a
  # separate collection with no PUT of its own.
  if ! gh api "repos/$REPO/environments/$env_name/deployment-branch-policies" \
         --jq '.branch_policies[].name' 2>/dev/null | grep -qxF "$DEPLOY_BRANCH"; then
    gh api -X POST "repos/$REPO/environments/$env_name/deployment-branch-policies" \
      -f "name=$DEPLOY_BRANCH" -f 'type=branch' >/dev/null
  fi

  printf '%-6s %s (%s)\n' "$action" "$env_name" "$gate"
done

echo
echo "$created created, $updated updated."
[[ "$DRY_RUN" == "1" ]] && { echo "(dry run - nothing was changed)"; exit 0; }

# Which of them still lack a token. Read-only: the secret's name, never a value.
MISSING_TOKEN=()
for entry in "${ENVIRONMENTS[@]}"; do
  IFS='|' read -r target layer gate <<<"$entry"
  env_name="${target}-${layer}-apply"
  gh api "repos/$REPO/environments/$env_name/secrets/CLOUDFLARE_API_TOKEN" >/dev/null 2>&1 \
    || MISSING_TOKEN+=("$env_name")
done

cat <<EOF

Each environment needs its OWN scoped CLOUDFLARE_API_TOKEN - one per layer,
per .github/workflows/README.md. Reusing one across two layers defeats the split.
An apply environment without one also fails state-forget.yml and state-unlock.yml,
which take a token-less environment for one that was never set up.
$((${#ENVIRONMENTS[@]} - ${#MISSING_TOKEN[@]})) of ${#ENVIRONMENTS[@]} already hold one. Set the rest by typing the value at the
prompt, so it stays out of shell history:

$(for env_name in "${MISSING_TOKEN[@]}"; do
    echo "  gh secret set CLOUDFLARE_API_TOKEN --repo $REPO --env $env_name"
  done)

Each scope also needs its plan environment, created by hand with a read-only
token and no reviewers:

$(for entry in "${ENVIRONMENTS[@]}"; do echo "  ${entry%%|*}-plan"; done | LC_ALL=C sort -u)

State: with a bucket per scope (TF_BACKEND_BUCKET_PREFIX), every environment
above also holds that scope's R2_ACCESS_KEY_ID and R2_SECRET_ACCESS_KEY. Once
the plan environments exist, set them with
  bash .github/scripts/bootstrap-state-backend.sh
and re-run it with ROTATE=1 whenever this script has created a new environment
in a scope that already had keys.

Eight layers also take a secret that is not a Cloudflare token, on the same terms:
  zerotrust       TF_VAR_IDENTITY_PROVIDER_SECRETS           {"entra_id":"<client secret>"}, or {} if none
  wan             TF_VAR_WAN_IPSEC_TUNNEL_PSKS               once wan_ipsec_tunnels is populated
                  TF_VAR_WAN_BGP_MD5_KEYS                    where a tunnel peers over BGP
  logpush         TF_VAR_LOGPUSH_DESTINATION_SECRETS         {"<job key>":"<destination URI, credential included>"}
                  TF_VAR_LOGPUSH_OWNERSHIP_CHALLENGES        {"<job key>":"<token>"}, where a destination asks for one
  device_posture  TF_VAR_DEVICE_POSTURE_INTEGRATION_SECRETS  {"<integration key>":{"client_secret":"<secret>"}}
  origin_pulls    TF_VAR_ORIGIN_PULL_CERTIFICATES            {"<certificate key>":{"certificate":"<PEM>","private_key":"<PEM>"}}
                                                             PEM line breaks must survive: jq -Rs . over each file
                                                             Only needed where a zone uploads a certificate of its own
  notifications   TF_VAR_NOTIFICATION_WEBHOOK_SECRETS        {"<webhook key>":{"url":"<URL>","secret":"<secret>"}}
                                                             Only needed where a webhook URL is a credential or it has a secret
  pages           TF_VAR_PAGES_PROJECT_SECRETS               {"<project key>":{"production":{"<NAME>":"<value>"}}}
                                                             Only needed where a project lists secret_names
  certificates    TF_VAR_CUSTOM_CERTIFICATES                 {"<certificate key>":{"certificate":"<PEM>","private_key":"<PEM>"}}
                                                             Only needed where a zone uploads a custom certificate
All of them go in the plan environment of the scope whose layer reads them
(<account>-plan, or <account>-<env>-plan for an environment folder), not an
apply environment: the plan reads them, and apply runs the saved plan without
re-reading TF_VAR_.
The zerotrust one is exported on every zerotrust plan, so it must be set in the
<account>-plan of each account with a zerotrust.tfvars - to {} if there is
nothing to put in it. zerotrust is platform-only, so an <account>-<env>-plan
never needs it.
EOF
