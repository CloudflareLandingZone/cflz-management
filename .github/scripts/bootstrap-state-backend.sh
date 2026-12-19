#!/usr/bin/env bash

# bootstrap-state-backend.sh - give every scope its own Terraform state bucket
# and its own R2 keys.
#
# With one shared bucket and repository-level R2 keys, every job can read every
# scope's state, and state holds secrets in plain text. This script sets up the
# other layout (TF_BACKEND_BUCKET_PREFIX, see tf-state-bucket.sh). For each
# scope - an account folder ("platform") or an environment folder inside it - it:
#
#   1. creates the R2 bucket <prefix>-<account>-<scope>, if it is not there;
#   2. creates an account-owned Cloudflare API token that can read and write
#      objects in that one bucket and nothing else;
#   3. stores the token's S3 credentials as R2_ACCESS_KEY_ID and
#      R2_SECRET_ACCESS_KEY in the scope's GitHub Environments: its plan
#      environment and the apply environment of each layer that runs there.
#
# The credentials go from the Cloudflare API straight into GitHub. They are
# never printed and never written to disk.
#
# Run it by hand, after bootstrap-environments.sh and after the plan
# environments exist: it sets secrets only in environments that are already
# there, because one it created itself would have no reviewers and no branch
# policy. Re-run it with ROTATE=1 whenever a layer's apply environment is added
# to a scope: a secret cannot be read back, so the scope's keys are rolled and
# set again everywhere.
#
# It does NOT move existing state and does NOT switch the pipeline over. Until
# TF_BACKEND_BUCKET_PREFIX is set the workflows still address the shared bucket,
# and from the moment this script has run they do so with keys that cannot open
# it, so plans and applies fail (they do not run against empty state). Follow
# "Moving to a state bucket per scope" in .github/workflows/README.md.
#
# Requires curl, jq and gh (authenticated, `repo` scope).
#
# Reads from the environment (prompts for the token if unset):
#   TF_BACKEND_BUCKET_PREFIX  Bucket name prefix, e.g. yourorg-tfstate. Defaults
#                             to the repository variable of that name.
#   TF_BACKEND_ENDPOINT       https://<state-account-id>.r2.cloudflarestorage.com.
#                             Defaults to the repository variable. The account
#                             that holds state is read out of it.
#   CLOUDFLARE_USER_TOKEN     API token on the state account with
#                             Account API Tokens:Edit and Workers R2 Storage:Edit.
#                             Delete it afterwards.
#   REPO                      owner/name. Defaults to the origin remote.
#   ONLY_ACCOUNT              Restrict to one account folder.
#   ONLY_SCOPE                Restrict to "platform" or one environment folder name.
#   ROTATE                    1 = roll the keys of a scope that already has a
#                             token, and set them again. Runs in flight on that
#                             scope lose access to state. Default 0: skip it.
#   R2_JURISDICTION           default | eu | fedramp. Must match the endpoint.
#   R2_LOCATION_HINT          Optional location hint for new buckets (weur, enam, ...).
#   DRY_RUN                   1 = print what would be done, touch nothing.

set -euo pipefail

for tool in curl jq gh; do
  command -v "$tool" >/dev/null 2>&1 || { echo "[ERROR] $tool is required but not installed." >&2; exit 1; }
done
if command -v sha256sum >/dev/null 2>&1; then
  sha256() { sha256sum | cut -d' ' -f1; }
elif command -v shasum >/dev/null 2>&1; then
  sha256() { shasum -a 256 | cut -d' ' -f1; }
else
  echo "[ERROR] sha256sum or shasum is required." >&2; exit 1
fi

DRY_RUN="${DRY_RUN:-0}"
ROTATE="${ROTATE:-0}"
ONLY_ACCOUNT="${ONLY_ACCOUNT:-all}"
ONLY_SCOPE="${ONLY_SCOPE:-all}"
JURISDICTION="${R2_JURISDICTION:-default}"
LOCATION_HINT="${R2_LOCATION_HINT:-}"

REPO_ROOT="$(git rev-parse --show-toplevel)"
cd "$REPO_ROOT"
REPO="${REPO:-$(git remote get-url origin | sed -E 's#(git@github\.com:|https://github\.com/)##; s#\.git$##')}"

repo_var() { gh variable get "$1" --repo "$REPO" 2>/dev/null || true; }

PREFIX="${TF_BACKEND_BUCKET_PREFIX:-$(repo_var TF_BACKEND_BUCKET_PREFIX)}"
ENDPOINT="${TF_BACKEND_ENDPOINT:-$(repo_var TF_BACKEND_ENDPOINT)}"
[[ -n "$PREFIX" ]] || {
  echo "[ERROR] TF_BACKEND_BUCKET_PREFIX is not set, here or as a repository variable." >&2
  echo "        Choose a prefix, e.g. TF_BACKEND_BUCKET_PREFIX=yourorg-tfstate" >&2; exit 1; }
[[ "$ENDPOINT" =~ ^https://([0-9a-f]{32})\.(eu\.|fedramp\.)?r2\.cloudflarestorage\.com/?$ ]] || {
  echo "[ERROR] TF_BACKEND_ENDPOINT must be https://<account-id>.r2.cloudflarestorage.com, got '${ENDPOINT:-<unset>}'." >&2; exit 1; }
STATE_ACCOUNT_ID="${BASH_REMATCH[1]}"
ENDPOINT="${ENDPOINT%/}"

# The same derivation the workflows use, so the two cannot disagree. `check`
# also fails on two scopes that would share a bucket name.
bucket_for() { TF_BACKEND_BUCKET='' TF_BACKEND_BUCKET_PREFIX="$PREFIX" bash .github/scripts/tf-state-bucket.sh name "$1" "$2"; }
TF_BACKEND_BUCKET='' TF_BACKEND_BUCKET_PREFIX="$PREFIX" bash .github/scripts/tf-state-bucket.sh check >/dev/null

list_subdirs() { find "$1" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | LC_ALL=C sort; }

# ---------------------------------------------------------------------------
# Scopes, and the GitHub Environments each one's jobs run in.
# ---------------------------------------------------------------------------
SCOPES=()        # "<account>|<scope>|<target>"
declare -A SCOPE_ENVS=()
for account in $(list_subdirs deployment/accounts); do
  [[ "$ONLY_ACCOUNT" == "all" || "$ONLY_ACCOUNT" == "$account" ]] || continue
  for scope in platform $(list_subdirs "deployment/accounts/$account"); do
    [[ "$ONLY_SCOPE" == "all" || "$ONLY_SCOPE" == "$scope" ]] || continue
    if [[ "$scope" == "platform" ]]; then
      target="$account"; dir="deployment/accounts/$account"
    else
      target="$account-$scope"; dir="deployment/accounts/$account/$scope"
    fi
    envs=()
    for layer in $(list_subdirs deployment/layers); do
      [[ -f "$dir/$layer.tfvars" ]] && envs+=("$target-$layer-apply")
    done
    # No layer runs here, so nothing ever reads state for it.
    [[ ${#envs[@]} -gt 0 ]] || continue
    SCOPES+=("$account|$scope|$target")
    SCOPE_ENVS["$account|$scope"]="$target-plan ${envs[*]}"
  done
done
[[ ${#SCOPES[@]} -gt 0 ]] || {
  echo "[ERROR] no scope matches ONLY_ACCOUNT='$ONLY_ACCOUNT' ONLY_SCOPE='$ONLY_SCOPE'." >&2; exit 1; }

echo "Repo:          $REPO"
echo "State account: $STATE_ACCOUNT_ID (jurisdiction $JURISDICTION)"
echo "Bucket prefix: $PREFIX"
echo "Scopes:        ${#SCOPES[@]}"
[[ "$DRY_RUN" == "1" ]] && echo "Dry run:       nothing will be changed"
echo

AUTH_TOKEN="${CLOUDFLARE_USER_TOKEN:-}"
if [[ -z "$AUTH_TOKEN" && "$DRY_RUN" != "1" ]]; then
  read -r -s -p "Cloudflare API token (Account API Tokens:Edit + Workers R2 Storage:Edit on the state account): " AUTH_TOKEN
  echo
  [[ -n "$AUTH_TOKEN" ]] || { echo "[ERROR] a token is required." >&2; exit 1; }
fi

API="https://api.cloudflare.com/client/v4/accounts/$STATE_ACCOUNT_ID"

# The token goes in a curl config on stdin, not on the command line, where any
# local process could read it.
cf() { # <method> <path> [json body] [extra header]
  local method="$1" path="$2" body="${3:-}" header="${4:-}"
  local args=(-sS -X "$method" "$API$path" -H 'Content-Type: application/json' -K -)
  [[ -n "$body"   ]] && args+=(--data "$body")
  [[ -n "$header" ]] && args+=(-H "$header")
  curl "${args[@]}" <<<"header = \"Authorization: Bearer $AUTH_TOKEN\""
}
ok() { [[ "$(jq -r '.success // false' <<<"$1")" == "true" ]]; }
die_api() { echo "[ERROR] $1" >&2; jq -c '.errors // .' <<<"$2" >&2 || true; exit 1; }

if [[ "$DRY_RUN" != "1" ]]; then
  # Looked up by name: permission group IDs are not published for these.
  resp="$(cf GET /tokens/permission_groups)"
  ok "$resp" || die_api "could not list permission groups (does the token hold Account API Tokens:Edit?)" "$resp"
  PERM_ID="$(jq -r '[.result[] | select(.name == "Workers R2 Storage Bucket Item Write")] | first | .id // empty' <<<"$resp")"
  [[ -n "$PERM_ID" ]] || { echo "[ERROR] permission group 'Workers R2 Storage Bucket Item Write' not found." >&2; exit 1; }

  # Every existing token, as "id<TAB>name", to find a scope that already has one.
  EXISTING_TOKENS=""
  page=1
  while :; do
    resp="$(cf GET "/tokens?per_page=50&page=$page")"
    ok "$resp" || die_api "could not list account tokens" "$resp"
    EXISTING_TOKENS+="$(jq -r '.result[] | [.id, .name] | @tsv' <<<"$resp")"$'\n'
    [[ "$(jq -r '.result | length' <<<"$resp")" -eq 50 ]] || break
    page=$((page + 1))
  done
fi

set_secret() { # <environment> <name> ; value on stdin
  gh secret set "$2" --repo "$REPO" --env "$1" >/dev/null
}

# Advisory. A new key takes a few seconds to reach R2, and an older curl signs
# S3 requests differently, so a failure here is a warning, never a stop.
verify_key() { # <bucket> <access key id> <secret>
  local code="" i
  for i in 1 2 3 4 5 6; do
    code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 15 \
      --aws-sigv4 'aws:amz:auto:s3' -K - \
      "$ENDPOINT/$1?list-type=2&max-keys=1" <<<"user = \"$2:$3\"" 2>/dev/null || echo 000)"
    [[ "$code" == "200" ]] && { echo "  verified: the key can list $1"; return 0; }
    sleep 5
  done
  echo "  [WARNING] could not confirm the key against $1 (HTTP $code). The first plan will show whether it works."
}

done_scopes=0
SKIPPED_SCOPES=()
MISSING_ENVS=()
for entry in "${SCOPES[@]}"; do
  IFS='|' read -r account scope target <<<"$entry"
  bucket="$(bucket_for "$account" "$scope")"
  token_name="terraform-state-$account-$scope"
  read -r -a envs <<<"${SCOPE_ENVS["$account|$scope"]}"
  echo "$account / $scope -> $bucket (token $token_name)"

  # Only environments that exist. `gh secret set` on a missing one would fail,
  # and creating it here would create it with no reviewers and any branch.
  present=()
  for env_name in "${envs[@]}"; do
    if gh api "repos/$REPO/environments/$env_name" >/dev/null 2>&1; then
      present+=("$env_name")
    else
      MISSING_ENVS+=("$env_name")
    fi
  done

  if [[ "$DRY_RUN" == "1" ]]; then
    echo "  would create the bucket and token if missing, and set the keys in ${#present[@]} of ${#envs[@]} environment(s)"
    continue
  fi
  if [[ ${#present[@]} -eq 0 ]]; then
    echo "  [WARNING] none of its environments exist yet - skipped"
    SKIPPED_SCOPES+=("$account / $scope (no environments)")
    continue
  fi

  token_id="$(awk -F'\t' -v n="$token_name" '$2 == n { print $1; exit }' <<<"$EXISTING_TOKENS")"
  if [[ -n "$token_id" && "$ROTATE" != "1" ]]; then
    echo "  token already exists - skipped. ROTATE=1 rolls its keys and sets them again."
    SKIPPED_SCOPES+=("$account / $scope (token exists)")
    continue
  fi

  resp="$(cf GET "/r2/buckets/$bucket" '' "cf-r2-jurisdiction: $JURISDICTION")"
  if ok "$resp"; then
    echo "  bucket exists"
  else
    body="$(jq -c -n --arg name "$bucket" --arg hint "$LOCATION_HINT" \
      '{name: $name} + (if $hint != "" then {locationHint: $hint} else {} end)')"
    resp="$(cf POST /r2/buckets "$body" "cf-r2-jurisdiction: $JURISDICTION")"
    ok "$resp" || die_api "could not create bucket $bucket (does the token hold Workers R2 Storage:Edit?)" "$resp"
    echo "  bucket created"
  fi

  if [[ -n "$token_id" ]]; then
    resp="$(cf PUT "/tokens/$token_id/value" '{}')"
    ok "$resp" || die_api "could not roll token $token_name" "$resp"
    token_value="$(jq -r '.result' <<<"$resp")"
    echo "  token rolled"
  else
    # Object read and write on this bucket alone: it cannot list, create or
    # delete buckets, and it cannot open another scope's.
    body="$(jq -c -n --arg name "$token_name" --arg perm "$PERM_ID" \
      --arg res "com.cloudflare.edge.r2.bucket.${STATE_ACCOUNT_ID}_${JURISDICTION}_${bucket}" \
      '{name: $name, policies: [{effect: "allow", permission_groups: [{id: $perm}], resources: {($res): "*"}}]}')"
    resp="$(cf POST /tokens "$body")"
    ok "$resp" || die_api "could not create token $token_name" "$resp"
    token_id="$(jq -r '.result.id' <<<"$resp")"
    token_value="$(jq -r '.result.value' <<<"$resp")"
    echo "  token created"
  fi
  [[ -n "$token_value" && "$token_value" != "null" ]] || { echo "[ERROR] the API returned no token value for $token_name." >&2; exit 1; }

  # R2's S3 credentials are derived from the API token: the access key ID is
  # the token's ID, the secret access key the SHA-256 of its value.
  secret_key="$(printf '%s' "$token_value" | sha256)"
  unset token_value

  for env_name in "${present[@]}"; do
    printf '%s' "$token_id"   | set_secret "$env_name" R2_ACCESS_KEY_ID
    printf '%s' "$secret_key" | set_secret "$env_name" R2_SECRET_ACCESS_KEY
  done
  echo "  keys set in ${#present[@]} environment(s)"
  verify_key "$bucket" "$token_id" "$secret_key"
  unset secret_key
  done_scopes=$((done_scopes + 1))
done

echo
[[ "$DRY_RUN" == "1" ]] && { echo "(dry run - nothing was changed)"; }
echo "$done_scopes of ${#SCOPES[@]} scope(s) set up."
if [[ ${#SKIPPED_SCOPES[@]} -gt 0 ]]; then
  echo
  echo "Skipped:"
  printf '  %s\n' "${SKIPPED_SCOPES[@]}"
fi
if [[ ${#MISSING_ENVS[@]} -gt 0 ]]; then
  cat <<EOF

These GitHub Environments do not exist, so they hold no state keys and their
jobs will fail with "missing secret R2_ACCESS_KEY_ID". Create them (apply
environments with bootstrap-environments.sh, plan environments by hand), then
re-run this script with ROTATE=1 for the scope:

$(printf '  %s\n' "${MISSING_ENVS[@]}")
EOF
fi

cat <<EOF

Each bucket is a secret store: keep it private, with no public bucket URL and no
custom domain.

Next, if this repository is moving off a shared bucket, follow "Moving to a
state bucket per scope" in .github/workflows/README.md: copy each scope's state
into its bucket, then

  gh variable set TF_BACKEND_BUCKET_PREFIX --repo $REPO --body "$PREFIX"
  gh variable delete TF_BACKEND_BUCKET --repo $REPO
  gh secret delete R2_ACCESS_KEY_ID --repo $REPO
  gh secret delete R2_SECRET_ACCESS_KEY --repo $REPO

Runs refuse to start while TF_BACKEND_BUCKET_PREFIX is set and a
repository-level R2 key still exists.
EOF
