#!/usr/bin/env bash

# bootstrap-account-tokens.sh - create Cloudflare Account-Owned API Tokens
# for the Cloudflare Landing Zone pipelines, scoped per layer and exported to CSV.
#
# User API access required to run this script:
#   Account API Tokens:Edit (Account API Tokens Write)
#
# Reference:
#   Account-Owned Tokens: https://developers.cloudflare.com/fundamentals/api/get-started/account-owned-tokens/
#   Create Account Token API: https://developers.cloudflare.com/api/resources/accounts/subresources/tokens/methods/create/
#
# WARNING:
#   The token values will be exported to a CSV file. You must import them into
#   GitHub Environment Secrets (or Azure Key Vault) immediately and securely
#   delete the CSV file. If a token is compromised, rotate it at once.
#
# Reads from the environment (or prompts interactively):
#   CLOUDFLARE_ACCOUNT_ID   Target Cloudflare Account ID (always prompted if unset).
#   CLOUDFLARE_USER_TOKEN   User API Token with Account API Tokens Write permission.
#   CSV_OUTPUT_PATH         Destination path for exported CSV.
#   DRY_RUN                 1 = print planned tokens and policy payloads, touch nothing.
#   ONLY_TOKEN              Restrict creation to a single token name (optional).
#   TOKEN_ENVIRONMENT       Environment folder name (prod, dev, ...). Unset = the
#                           platform scope: tokens for <account>-plan and
#                           <account>-<layer>-apply. Set = a separate set for
#                           that environment's <account>-<env>-plan and
#                           <account>-<env>-<layer>-apply, named
#                           terraform-<env>-..., so dev and prod never share a
#                           credential. Platform-only layers and the per-account
#                           tags token are left out of an environment's set.
#                           Separate, not narrower: every token is account-owned
#                           and its grants cover the whole account (all zones,
#                           all Workers, ...), so prod's dns token can still edit
#                           a dev zone. The split is in which GitHub Environment,
#                           behind which reviewers, holds each token.
#   TOKEN_ACCOUNT           Account folder name under deployment/accounts/
#                           (optional). Set = only the tokens for layers that
#                           have a <layer>.tfvars in that folder (or in its
#                           TOKEN_ENVIRONMENT subfolder), and the next steps
#                           print exact GitHub Environment names. Needs the
#                           script to be run from the repository checkout.
#   ACCOUNT_WAF            1 = add Account WAF Write to terraform-waf-apply, for an
#                           account with the account-level WAF entitlement (optional).

# If running script from PowerShell session use:
# $env:CLOUDFLARE_ACCOUNT_ID = "1234"
# $env:CLOUDFLARE_USER_TOKEN = "cfut_12345"
# $env:DRY_RUN = "0"
# & "C:\Program Files\Git\bin\bash.exe" .github/scripts/bootstrap-account-tokens.sh

set -euo pipefail

# ---------------------------------------------------------------------------
# Prerequisites and CLI checks
# ---------------------------------------------------------------------------
# Auto-discover jq if not in default PATH (e.g. WinGet, Scoop, Chocolatey on Windows)
if ! command -v jq >/dev/null 2>&1; then
  for candidate in \
    /c/Users/*/AppData/Local/Microsoft/WinGet/Packages/jqlang.jq_*/jq.exe \
    /c/Users/*/AppData/Local/Microsoft/WinGet/Links/jq.exe \
    "$HOME/AppData/Local/Microsoft/WinGet/Packages"/jqlang.jq_*/jq.exe \
    "$HOME/AppData/Local/Microsoft/WinGet/Links/jq.exe" \
    /c/Users/*/scoop/shims/jq.exe \
    /c/ProgramData/chocolatey/bin/jq.exe \
    /usr/local/bin/jq \
    /opt/homebrew/bin/jq; do
    if [[ -f "$candidate" ]]; then
      export PATH="$PATH:$(dirname "$candidate")"
      break
    fi
  done
fi

command -v curl >/dev/null 2>&1 || { echo "[ERROR] curl is required but not installed." >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "[ERROR] jq is required but not installed or found in PATH. Install via 'winget install jqlang.jq'." >&2; exit 1; }

DRY_RUN="${DRY_RUN:-0}"
ONLY_TOKEN="${ONLY_TOKEN:-all}"
ACCOUNT_WAF="${ACCOUNT_WAF:-0}"
TOKEN_ENVIRONMENT="${TOKEN_ENVIRONMENT:-}"

if [[ -n "$TOKEN_ENVIRONMENT" && ! "$TOKEN_ENVIRONMENT" =~ ^[a-z0-9][a-z0-9_]*$ ]]; then
  echo "[ERROR] TOKEN_ENVIRONMENT must be an environment folder name (lowercase letters, digits, underscores), got '$TOKEN_ENVIRONMENT'." >&2
  exit 1
fi
# Reserved by tf-matrix.sh, which rejects folders with these names.
if [[ "$TOKEN_ENVIRONMENT" == "platform" || "$TOKEN_ENVIRONMENT" == "all" ]]; then
  echo "[ERROR] TOKEN_ENVIRONMENT='$TOKEN_ENVIRONMENT' is reserved. Leave it unset for the platform (account-level) set." >&2
  exit 1
fi

# The account tree of the checkout this script sits in. Only used to check
# TOKEN_ENVIRONMENT / TOKEN_ACCOUNT and to narrow the set; the script still
# runs from a copy outside the repository when neither needs it.
ACCOUNTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." 2>/dev/null && pwd || true)/deployment/accounts"
TOKEN_ACCOUNT="${TOKEN_ACCOUNT:-}"
SCOPE_DIR=""
if [[ -n "$TOKEN_ACCOUNT" ]]; then
  SCOPE_DIR="$ACCOUNTS_DIR/$TOKEN_ACCOUNT${TOKEN_ENVIRONMENT:+/$TOKEN_ENVIRONMENT}"
  if [[ ! -d "$SCOPE_DIR" ]]; then
    echo "[ERROR] TOKEN_ACCOUNT='$TOKEN_ACCOUNT'${TOKEN_ENVIRONMENT:+ with TOKEN_ENVIRONMENT='$TOKEN_ENVIRONMENT'}: no folder $SCOPE_DIR." >&2
    exit 1
  fi
elif [[ -n "$TOKEN_ENVIRONMENT" && -d "$ACCOUNTS_DIR" ]]; then
  # A typo here would mint a full write set under a name no environment uses.
  found=false
  for d in "$ACCOUNTS_DIR"/*/"$TOKEN_ENVIRONMENT"; do
    if [[ -d "$d" ]]; then found=true; fi
  done
  if [[ "$found" != true ]]; then
    echo "[ERROR] No account in $ACCOUNTS_DIR has an environment folder '$TOKEN_ENVIRONMENT'." >&2
    echo "        Create deployment/accounts/<account>/$TOKEN_ENVIRONMENT/ first, or check the spelling." >&2
    exit 1
  fi
fi

# Platform-only layers (each has a scope.tf with deployment_scope = "platform"), plus the
# tags token, which is one per account. None of them belongs to an environment.
PLATFORM_ONLY_TOKENS=(
  "terraform-accountgovernance-apply"
  "terraform-deviceposture-apply"
  "terraform-devices-apply"
  "terraform-gateway-apply"
  "terraform-tags-apply"
  "terraform-wan-apply"
  "terraform-zerotrust-apply"
)

# The name a token is created under: terraform-plan -> terraform-prod-plan.
display_name() {
  if [[ -n "$TOKEN_ENVIRONMENT" ]]; then echo "terraform-${TOKEN_ENVIRONMENT}-${1#terraform-}"; else echo "$1"; fi
}

# The layer directory each apply token is for, which is also what its GitHub
# Environment is named after. terraform-plan has none; tags is the resource-tags
# job, not a layer.
declare -A TOKEN_LAYER=(
  ["terraform-accountgovernance-apply"]="account_governance"
  ["terraform-aigateway-apply"]="ai_gateway"
  ["terraform-certificates-apply"]="certificates"
  ["terraform-d1-apply"]="d1"
  ["terraform-deviceposture-apply"]="device_posture"
  ["terraform-devices-apply"]="devices"
  ["terraform-dns-apply"]="dns"
  ["terraform-gateway-apply"]="gateway"
  ["terraform-loadbalancing-apply"]="load_balancing"
  ["terraform-logpush-apply"]="logpush"
  ["terraform-notifications-apply"]="notifications"
  ["terraform-originpulls-apply"]="origin_pulls"
  ["terraform-pages-apply"]="pages"
  ["terraform-r2-apply"]="r2"
  ["terraform-tags-apply"]="tags"
  ["terraform-tunnels-apply"]="tunnels"
  ["terraform-turnstile-apply"]="turnstile"
  ["terraform-waf-apply"]="waf"
  ["terraform-wan-apply"]="wan"
  ["terraform-workers-apply"]="workers"
  ["terraform-zerotrust-apply"]="zerotrust"
  ["terraform-zone-apply"]="zones"
)

# The GitHub Environment a token goes in, as bootstrap-environments.sh and the
# workflows name it.
gh_environment() {
  local account="${TOKEN_ACCOUNT:-<account_name>}"
  local target="${account}${TOKEN_ENVIRONMENT:+-$TOKEN_ENVIRONMENT}"
  case "$1" in
    terraform-plan)       echo "${target}-plan" ;;
    terraform-tags-apply) echo "${account}-tags-apply" ;;
    *)                    echo "${target}-${TOKEN_LAYER[$1]}-apply" ;;
  esac
}

echo "======================================================================"
echo " Cloudflare Landing Zone: Account-Owned API Token Provisioning"
echo "======================================================================"
echo

# ---------------------------------------------------------------------------
# Interactive inputs: Account ID, User Token, CSV Output Path
# ---------------------------------------------------------------------------
ACCOUNT_ID="${CLOUDFLARE_ACCOUNT_ID:-}"
if [[ -z "$ACCOUNT_ID" ]]; then
  read -r -p "Enter Cloudflare Account ID: " ACCOUNT_ID
  if [[ -z "$ACCOUNT_ID" ]]; then
    echo "[ERROR] Account ID is required and cannot be empty." >&2
    exit 1
  fi
fi

if [[ ! "$ACCOUNT_ID" =~ ^[a-fA-F0-9]{32}$ ]]; then
  echo "[WARNING] Account ID '$ACCOUNT_ID' does not match the standard 32-character hexadecimal format." >&2
fi

AUTH_TOKEN="${CLOUDFLARE_USER_TOKEN:-${CLOUDFLARE_API_TOKEN:-}}"
if [[ -z "$AUTH_TOKEN" ]]; then
  read -r -s -p "Enter User API Token (requires 'Account API Tokens Write'): " AUTH_TOKEN
  echo
  if [[ -z "$AUTH_TOKEN" ]]; then
    echo "[ERROR] User API Token is required to authenticate against Cloudflare API." >&2
    exit 1
  fi
fi

CSV_PATH="${CSV_OUTPUT_PATH:-}"
if [[ -z "$CSV_PATH" ]]; then
  default_csv="./cloudflare-account-tokens-${ACCOUNT_ID}${TOKEN_ENVIRONMENT:+-$TOKEN_ENVIRONMENT}.csv"
  read -r -p "Enter destination path for secrets CSV [default: ${default_csv}]: " CSV_PATH
  CSV_PATH="${CSV_PATH:-$default_csv}"
fi

if [[ -d "$CSV_PATH" || "$CSV_PATH" =~ [/\\]$ ]]; then
  CSV_PATH="${CSV_PATH%/}/cloudflare-account-tokens-${ACCOUNT_ID}${TOKEN_ENVIRONMENT:+-$TOKEN_ENVIRONMENT}.csv"
fi

# Checked before any token is created. The CSV is the only copy of each token
# value, so overwriting one not yet imported - e.g. the platform set, by an
# environment run straight after it - would leave live tokens nobody can read.
if [[ "$DRY_RUN" != "1" && -s "$CSV_PATH" ]]; then
  echo "[ERROR] $CSV_PATH already exists and may hold token values not yet imported." >&2
  echo "        Import and delete it, or choose another CSV_OUTPUT_PATH." >&2
  exit 1
fi

echo
echo "Configuration Summary:"
echo "  Account ID:     $ACCOUNT_ID"
echo "  CSV Output:     $CSV_PATH"
echo "  Token Filter:   $ONLY_TOKEN"
echo "  Scope:          ${TOKEN_ENVIRONMENT:-platform (account level)}"
echo "  Account Folder: ${TOKEN_ACCOUNT:-any (not narrowed)}"
echo "  Dry Run:        $([[ "$DRY_RUN" == "1" ]] && echo "Enabled (no changes will be made)" || echo "Disabled (tokens will be generated)")"
echo

echo "Fetching available permission groups from Cloudflare API..."

API_BASE="https://api.cloudflare.com/client/v4"

PERM_GROUPS_RESP="$(curl -sS -X GET "${API_BASE}/user/tokens/permission_groups" \
  -H "Authorization: Bearer ${AUTH_TOKEN}" \
  -H "Content-Type: application/json")"

SUCCESS="$(echo "$PERM_GROUPS_RESP" | jq -r '.success // false')"
if [[ "$SUCCESS" != "true" ]]; then
  PERM_GROUPS_RESP="$(curl -sS -X GET "${API_BASE}/accounts/${ACCOUNT_ID}/tokens/permission_groups" \
    -H "Authorization: Bearer ${AUTH_TOKEN}" \
    -H "Content-Type: application/json")"
  SUCCESS="$(echo "$PERM_GROUPS_RESP" | jq -r '.success // false')"
fi

if [[ "$SUCCESS" != "true" ]]; then
  echo "[ERROR] Failed to fetch permission groups from Cloudflare API." >&2
  echo "$PERM_GROUPS_RESP" | jq '.errors' >&2
  exit 1
fi

PERM_GROUPS_JSON="$(echo "$PERM_GROUPS_RESP" | jq '.result')"

# Prints the ID of the first permission group matching a candidate name: an
# exact (normalised) match first, then a substring match. Each argument is a
# candidate and may hold '|'-separated synonyms.
resolve_perm_id() {
  local scope_type="$1" # "account" or "zone" or "any"
  shift
  local candidates=("$@")
  local match_id=""

  for candidate in "${candidates[@]}"; do
    IFS='|' read -ra synonyms <<< "$candidate"
    for pattern in "${synonyms[@]}"; do
      local norm_pattern
      norm_pattern="$(echo "$pattern" | sed -E 's/[:\-_]/ /g; s/\bEdit\b/Write/I; s/ +/ /g; s/^ +| +$//g')"

      match_id="$(echo "$PERM_GROUPS_JSON" | jq -r --arg pat "$norm_pattern" --arg orig "$pattern" --arg scope "$scope_type" '
        [
          .[] |
          select(
            if $scope == "account" then ((.scopes // []) | index("com.cloudflare.api.account") != null)
            elif $scope == "zone" then ((.scopes // []) | index("com.cloudflare.api.account.zone") != null)
            else true end
          ) |
          select(
            ((.name | ascii_downcase | gsub("[:\\-_]"; " ") | gsub(" +"; " ")) == ($pat | ascii_downcase)) or
            ((.name | ascii_downcase) == ($orig | ascii_downcase)) or
            ((.name | ascii_downcase) == ($pat | ascii_downcase))
          )
        ] | first | .id // empty
      ')"

      if [[ -z "$match_id" ]]; then
        match_id="$(echo "$PERM_GROUPS_JSON" | jq -r --arg pat "$norm_pattern" --arg scope "$scope_type" '
          [
            .[] |
            select(
              if $scope == "account" then ((.scopes // []) | index("com.cloudflare.api.account") != null)
              elif $scope == "zone" then ((.scopes // []) | index("com.cloudflare.api.account.zone") != null)
              else true end
            ) |
            select(
              (.name | ascii_downcase | gsub("[:\\-_]"; " ")) | contains($pat | ascii_downcase)
            )
          ] | first | .id // empty
        ')"
      fi

      if [[ -n "$match_id" ]]; then
        echo "$match_id"
        return 0
      fi
    done
  done

  echo "[ERROR] Could not resolve permission group ID for: '$1' (scope: ${scope_type:-any})" >&2
  return 1
}

# Helper function to resolve multiple permissions to JSON array of objects
build_perm_array() {
  local scope_type="$1"
  shift
  local ids=()
  for perm_candidate in "$@"; do
    local pid
    pid="$(resolve_perm_id "$scope_type" "$perm_candidate")" || return 1
    ids+=("{\"id\":\"$pid\"}")
  done
  (IFS=,; echo "[${ids[*]}]")
}

# Helpers to find Read permissions by scope
get_account_read_perms() {
  echo "$PERM_GROUPS_JSON" | jq '[ .[] | select(((.scopes // []) | index("com.cloudflare.api.account") != null) and ((.name | endswith("Read")) or (.name | endswith(" Read")))) | {id: .id} ]'
}

get_zone_read_perms() {
  echo "$PERM_GROUPS_JSON" | jq '[ .[] | select(((.scopes // []) | index("com.cloudflare.api.account.zone") != null) and ((.name | endswith("Read")) or (.name | endswith(" Read")))) | {id: .id} ]'
}

# Helper to find all Zero Trust & Access Edit permissions
get_all_zerotrust_write_perms() {
  echo "$PERM_GROUPS_JSON" | jq '[
    .[] | 
    select(
      ((.name | contains("Zero Trust")) or (.name | contains("Access"))) and 
      ((.name | endswith("Write")) or (.name | endswith("Edit")))
    ) | 
    {id: .id}
  ]'
}

# Resource Tagging write permissions at one scope ("account" or "zone"). The
# beta's permission groups are not in Cloudflare's published list, so they are
# found by name. "Access: Tags" (Access application tags) is excluded, or a
# loose match on "Tags" would grant Access write.
get_tagging_write_perms() {
  echo "$PERM_GROUPS_JSON" | jq --arg scope "$1" '[
    .[] |
    select(
      if $scope == "account" then ((.scopes // []) | index("com.cloudflare.api.account") != null)
      else ((.scopes // []) | index("com.cloudflare.api.account.zone") != null) end
    ) |
    select(
      (.name | test("(^| )tag"; "i")) and
      (.name | test("access"; "i") | not) and
      ((.name | endswith("Write")) or (.name | endswith("Edit")))
    ) |
    {id: .id}
  ]'
}

echo "Permission catalogue loaded successfully."
echo

# ---------------------------------------------------------------------------
# Define Token Specifications
# ---------------------------------------------------------------------------
# Resources strings for Account-owned tokens:
#   Account scope:  "com.cloudflare.api.account.<ACCOUNT_ID>": "*"
#   Domains scope:  "com.cloudflare.api.account.zone.*": "*"
ACCOUNT_RESOURCE="com.cloudflare.api.account.${ACCOUNT_ID}"
ZONE_RESOURCE="com.cloudflare.api.account.zone.*"

declare -A TOKEN_SPECS

# 1. terraform-plan: All Read permissions split into Account and Zone policies
PLAN_ACCT_READ_PERMS="$(get_account_read_perms)"
PLAN_ZONE_READ_PERMS="$(get_zone_read_perms)"
TOKEN_SPECS["terraform-plan"]="$(cat <<JSON
{
  "name": "terraform-plan",
  "policies": [
    {
      "effect": "allow",
      "permission_groups": $PLAN_ACCT_READ_PERMS,
      "resources": {
        "$ACCOUNT_RESOURCE": "*"
      }
    },
    {
      "effect": "allow",
      "permission_groups": $PLAN_ZONE_READ_PERMS,
      "resources": {
        "$ACCOUNT_RESOURCE": {
          "$ZONE_RESOURCE": "*"
        }
      }
    }
  ]
}
JSON
)"

# 2. terraform-accountgovernance-apply
ACCT_GOV_PERMS="$(build_perm_array "account" "Account Settings:Edit|Account Settings Write")"
TOKEN_SPECS["terraform-accountgovernance-apply"]="$(cat <<JSON
{
  "name": "terraform-accountgovernance-apply",
  "policies": [
    {
      "effect": "allow",
      "permission_groups": $ACCT_GOV_PERMS,
      "resources": {
        "$ACCOUNT_RESOURCE": "*"
      }
    }
  ]
}
JSON
)"

# 3. terraform-gateway-apply
GATEWAY_PERMS="$(build_perm_array "account" "Zero Trust:Edit|Zero Trust Write")"
TOKEN_SPECS["terraform-gateway-apply"]="$(cat <<JSON
{
  "name": "terraform-gateway-apply",
  "policies": [
    {
      "effect": "allow",
      "permission_groups": $GATEWAY_PERMS,
      "resources": {
        "$ACCOUNT_RESOURCE": "*"
      }
    }
  ]
}
JSON
)"

# 4. terraform-loadbalancing-apply
LB_ZONE_PERMS="$(build_perm_array "zone" \
  "DNS:Read|DNS Read" \
  "Zone:Read|Zone Read" \
  "Zone Load Balancers:Edit|Zone Load Balancers Write|Load Balancing:Edit|Load Balancing Write|Load Balancers Write|Load Balancing")"
LB_ACCT_PERMS="$(build_perm_array "account" \
  "Account Load Balancers:Edit|Account Load Balancers Write|Load Balancers Account Write|Load Balancing: Monitors and Pools Write|Load Balancing Write")"
TOKEN_SPECS["terraform-loadbalancing-apply"]="$(cat <<JSON
{
  "name": "terraform-loadbalancing-apply",
  "policies": [
    {
      "effect": "allow",
      "permission_groups": $LB_ZONE_PERMS,
      "resources": {
        "$ACCOUNT_RESOURCE": {
          "$ZONE_RESOURCE": "*"
        }
      }
    },
    {
      "effect": "allow",
      "permission_groups": $LB_ACCT_PERMS,
      "resources": {
        "$ACCOUNT_RESOURCE": "*"
      }
    }
  ]
}
JSON
)"

# 5. terraform-r2-apply
R2_ZONE_PERMS="$(build_perm_array "zone" "DNS:Edit|DNS Write" "Zone:Read|Zone Read")"
R2_ACCT_PERMS="$(build_perm_array "account" \
  "Workers R2 Data Catalog:Edit|Workers R2 Data Catalog Write|R2 Data Catalog Write|Workers R2 Storage Write" \
  "Workers R2 SQL:Edit|Workers R2 SQL Write|R2 SQL Write|Workers R2 Storage Write" \
  "Workers R2 Storage:Edit|Workers R2 Storage Write|R2 Storage Write")"
TOKEN_SPECS["terraform-r2-apply"]="$(cat <<JSON
{
  "name": "terraform-r2-apply",
  "policies": [
    {
      "effect": "allow",
      "permission_groups": $R2_ZONE_PERMS,
      "resources": {
        "$ACCOUNT_RESOURCE": {
          "$ZONE_RESOURCE": "*"
        }
      }
    },
    {
      "effect": "allow",
      "permission_groups": $R2_ACCT_PERMS,
      "resources": {
        "$ACCOUNT_RESOURCE": "*"
      }
    }
  ]
}
JSON
)"

# 5b. terraform-dns-apply
DNS_ZONE_PERMS="$(build_perm_array "zone" \
  "DNS:Edit|DNS Write" \
  "Zone:Read|Zone Read")"
TOKEN_SPECS["terraform-dns-apply"]="$(cat <<JSON
{
  "name": "terraform-dns-apply",
  "policies": [
    {
      "effect": "allow",
      "permission_groups": $DNS_ZONE_PERMS,
      "resources": {
        "$ACCOUNT_RESOURCE": {
          "$ZONE_RESOURCE": "*"
        }
      }
    }
  ]
}
JSON
)"

# 6. terraform-waf-apply
WAF_ZONE_PERMS="$(build_perm_array "zone" "Zone WAF Rules:Edit|Zone WAF Rules Write|Zone WAF:Edit|Zone WAF Write|WAF:Edit|WAF Write")"
TOKEN_SPECS["terraform-waf-apply"]="$(cat <<JSON
{
  "name": "terraform-waf-apply",
  "policies": [
    {
      "effect": "allow",
      "permission_groups": $WAF_ZONE_PERMS,
      "resources": {
        "$ACCOUNT_RESOURCE": {
          "$ZONE_RESOURCE": "*"
        }
      }
    }
  ]
}
JSON
)"
if [[ "$ACCOUNT_WAF" == "1" ]]; then
  WAF_ACCT_PERMS="$(build_perm_array "account" "Account WAF:Edit|Account WAF Write")"
  TOKEN_SPECS["terraform-waf-apply"]="$(echo "${TOKEN_SPECS["terraform-waf-apply"]}" | jq --argjson perms "$WAF_ACCT_PERMS" --arg account "$ACCOUNT_RESOURCE" \
    '.policies += [{effect: "allow", permission_groups: $perms, resources: {($account): "*"}}]')"
fi

# 7. terraform-wan-apply
WAN_ACCT_PERMS="$(build_perm_array "account" \
  "Magic Firewall:Edit|Magic Firewall Write" \
  "Magic Network Monitoring Config:Edit|Magic Network Monitoring Config Write|Magic Network Monitoring Write" \
  "Magic Transit:Edit|Magic Transit Write" \
  "Magic WAN:Edit|Magic WAN Write")"
TOKEN_SPECS["terraform-wan-apply"]="$(cat <<JSON
{
  "name": "terraform-wan-apply",
  "policies": [
    {
      "effect": "allow",
      "permission_groups": $WAN_ACCT_PERMS,
      "resources": {
        "$ACCOUNT_RESOURCE": "*"
      }
    }
  ]
}
JSON
)"

# 8. terraform-workers-apply
WORKERS_ACCT_PERMS="$(build_perm_array "account" \
  "Account Settings:Read|Account Settings Read" \
  "Cloudflare Agents:Edit|CF Agents:Edit|Cloudflare Agents Write|CF Agents Write|Agents Write|Cloudflare Agents Read" \
  "D1:Read|D1 Read" \
  "Pages:Edit|Pages Write" \
  "Queues:Edit|Queues Write" \
  "Secrets Store:Edit|Secrets Store Write" \
  "Workers CI:Edit|Workers CI Write|Workers CI Read" \
  "Workers Containers:Edit|Workers Containers Write|Workers Containers Read" \
  "Workers KV Storage:Edit|Workers KV Storage Write|Workers KV Write" \
  "Workers Observability:Edit|Workers Observability Write|Workers Observability Read" \
  "Workers R2 Storage:Edit|Workers R2 Storage Write" \
  "Workers Scripts:Edit|Workers Scripts Write" \
  "Workers Tail:Edit|Workers Tail Write|Workers Tail Read|Workers Tail:Read|Workers Tail")"
WORKERS_ZONE_PERMS="$(build_perm_array "zone" "Workers Routes:Edit|Workers Routes Write")"
TOKEN_SPECS["terraform-workers-apply"]="$(cat <<JSON
{
  "name": "terraform-workers-apply",
  "policies": [
    {
      "effect": "allow",
      "permission_groups": $WORKERS_ACCT_PERMS,
      "resources": {
        "$ACCOUNT_RESOURCE": "*"
      }
    },
    {
      "effect": "allow",
      "permission_groups": $WORKERS_ZONE_PERMS,
      "resources": {
        "$ACCOUNT_RESOURCE": {
          "$ZONE_RESOURCE": "*"
        }
      }
    }
  ]
}
JSON
)"

# 9. terraform-zerotrust-apply
ZT_ACCT_PERMS="$(get_all_zerotrust_write_perms)"
TOKEN_SPECS["terraform-zerotrust-apply"]="$(cat <<JSON
{
  "name": "terraform-zerotrust-apply",
  "policies": [
    {
      "effect": "allow",
      "permission_groups": $ZT_ACCT_PERMS,
      "resources": {
        "$ACCOUNT_RESOURCE": "*"
      }
    }
  ]
}
JSON
)"

# 9b. terraform-tunnels-apply
# Cloudflare Tunnel Write covers cloudflared tunnels and routes, not Mesh nodes
# (the API's warp_connector), which need the WARP connector group as well.
TUNNELS_ACCT_PERMS="$(build_perm_array "account" \
  "Cloudflare Tunnel:Edit|Cloudflare Tunnel Write|Cloudflare One Connectors Write" \
  "Cloudflare One Connector: WARP Write|Cloudflare One Connectors Write")"
TUNNELS_ZONE_PERMS="$(build_perm_array "zone" \
  "DNS:Edit|DNS Write" \
  "Zone:Read|Zone Read")"
TOKEN_SPECS["terraform-tunnels-apply"]="$(cat <<JSON
{
  "name": "terraform-tunnels-apply",
  "policies": [
    {
      "effect": "allow",
      "permission_groups": $TUNNELS_ACCT_PERMS,
      "resources": {
        "$ACCOUNT_RESOURCE": "*"
      }
    },
    {
      "effect": "allow",
      "permission_groups": $TUNNELS_ZONE_PERMS,
      "resources": {
        "$ACCOUNT_RESOURCE": {
          "$ZONE_RESOURCE": "*"
        }
      }
    }
  ]
}
JSON
)"

# 9c. terraform-logpush-apply
LOGPUSH_ACCT_PERMS="$(build_perm_array "account" \
  "Logs:Edit|Logs Write" \
  "Zero Trust: PII Read|Zero Trust PII Read")"
LOGPUSH_ZONE_PERMS="$(build_perm_array "zone" \
  "Logs:Edit|Logs Write" \
  "Zone:Read|Zone Read")"
TOKEN_SPECS["terraform-logpush-apply"]="$(cat <<JSON
{
  "name": "terraform-logpush-apply",
  "policies": [
    {
      "effect": "allow",
      "permission_groups": $LOGPUSH_ACCT_PERMS,
      "resources": {
        "$ACCOUNT_RESOURCE": "*"
      }
    },
    {
      "effect": "allow",
      "permission_groups": $LOGPUSH_ZONE_PERMS,
      "resources": {
        "$ACCOUNT_RESOURCE": {
          "$ZONE_RESOURCE": "*"
        }
      }
    }
  ]
}
JSON
)"

# 9d. terraform-deviceposture-apply
# Zero Trust Write is the only grant that reaches posture rules and service
# provider integrations - the same one the gateway token holds.
DEVICE_POSTURE_ACCT_PERMS="$(build_perm_array "account" "Zero Trust:Edit|Zero Trust Write")"
TOKEN_SPECS["terraform-deviceposture-apply"]="$(cat <<JSON
{
  "name": "terraform-deviceposture-apply",
  "policies": [
    {
      "effect": "allow",
      "permission_groups": $DEVICE_POSTURE_ACCT_PERMS,
      "resources": {
        "$ACCOUNT_RESOURCE": "*"
      }
    }
  ]
}
JSON
)"

# 9e. terraform-originpulls-apply
ORIGIN_PULLS_ZONE_PERMS="$(build_perm_array "zone" \
  "SSL and Certificates:Edit|SSL and Certificates Write" \
  "Zone:Read|Zone Read")"
TOKEN_SPECS["terraform-originpulls-apply"]="$(cat <<JSON
{
  "name": "terraform-originpulls-apply",
  "policies": [
    {
      "effect": "allow",
      "permission_groups": $ORIGIN_PULLS_ZONE_PERMS,
      "resources": {
        "$ACCOUNT_RESOURCE": {
          "$ZONE_RESOURCE": "*"
        }
      }
    }
  ]
}
JSON
)"

# 9f. terraform-turnstile-apply
TURNSTILE_ACCT_PERMS="$(build_perm_array "account" "Turnstile:Edit|Turnstile Sites Write|Turnstile Write")"
TOKEN_SPECS["terraform-turnstile-apply"]="$(cat <<JSON
{
  "name": "terraform-turnstile-apply",
  "policies": [
    {
      "effect": "allow",
      "permission_groups": $TURNSTILE_ACCT_PERMS,
      "resources": {
        "$ACCOUNT_RESOURCE": "*"
      }
    }
  ]
}
JSON
)"

# 9g. terraform-pages-apply
PAGES_ACCT_PERMS="$(build_perm_array "account" "Cloudflare Pages:Edit|Pages Write|Cloudflare Pages Write")"
PAGES_ZONE_PERMS="$(build_perm_array "zone" \
  "DNS:Edit|DNS Write" \
  "Zone:Read|Zone Read")"
TOKEN_SPECS["terraform-pages-apply"]="$(cat <<JSON
{
  "name": "terraform-pages-apply",
  "policies": [
    {
      "effect": "allow",
      "permission_groups": $PAGES_ACCT_PERMS,
      "resources": {
        "$ACCOUNT_RESOURCE": "*"
      }
    },
    {
      "effect": "allow",
      "permission_groups": $PAGES_ZONE_PERMS,
      "resources": {
        "$ACCOUNT_RESOURCE": {
          "$ZONE_RESOURCE": "*"
        }
      }
    }
  ]
}
JSON
)"

# 9h. terraform-aigateway-apply
AI_GATEWAY_ACCT_PERMS="$(build_perm_array "account" "AI Gateway:Edit|AI Gateway Write")"
TOKEN_SPECS["terraform-aigateway-apply"]="$(cat <<JSON
{
  "name": "terraform-aigateway-apply",
  "policies": [
    {
      "effect": "allow",
      "permission_groups": $AI_GATEWAY_ACCT_PERMS,
      "resources": {
        "$ACCOUNT_RESOURCE": "*"
      }
    }
  ]
}
JSON
)"

# 9i. terraform-d1-apply
# D1:Edit covers the databases, the name lookup that adopts existing ones, and
# the post-apply migrations, which run as queries. It also reads and writes every
# row on the account, which is why the workers token only gets D1:Read.
D1_ACCT_PERMS="$(build_perm_array "account" "D1:Edit|D1 Write")"
TOKEN_SPECS["terraform-d1-apply"]="$(cat <<JSON
{
  "name": "terraform-d1-apply",
  "policies": [
    {
      "effect": "allow",
      "permission_groups": $D1_ACCT_PERMS,
      "resources": {
        "$ACCOUNT_RESOURCE": "*"
      }
    }
  ]
}
JSON
)"

# 9j. terraform-notifications-apply
# Notifications:Edit covers policies and webhook destinations. Zone:Read is only
# needed when a policy names a zone_key, but is granted unconditionally like the
# other zone-reading layers.
NOTIFICATIONS_ACCT_PERMS="$(build_perm_array "account" "Notifications:Edit|Notifications Write")"
NOTIFICATIONS_ZONE_PERMS="$(build_perm_array "zone" "Zone:Read|Zone Read")"
TOKEN_SPECS["terraform-notifications-apply"]="$(cat <<JSON
{
  "name": "terraform-notifications-apply",
  "policies": [
    {
      "effect": "allow",
      "permission_groups": $NOTIFICATIONS_ACCT_PERMS,
      "resources": {
        "$ACCOUNT_RESOURCE": "*"
      }
    },
    {
      "effect": "allow",
      "permission_groups": $NOTIFICATIONS_ZONE_PERMS,
      "resources": {
        "$ACCOUNT_RESOURCE": {
          "$ZONE_RESOURCE": "*"
        }
      }
    }
  ]
}
JSON
)"

# 9k. terraform-devices-apply
DEVICES_ACCT_PERMS="$(build_perm_array "account" "Zero Trust:Edit|Zero Trust Write")"
TOKEN_SPECS["terraform-devices-apply"]="$(cat <<JSON
{
  "name": "terraform-devices-apply",
  "policies": [
    {
      "effect": "allow",
      "permission_groups": $DEVICES_ACCT_PERMS,
      "resources": {
        "$ACCOUNT_RESOURCE": "*"
      }
    }
  ]
}
JSON
)"

# 9l. terraform-certificates-apply
# The same grant as terraform-originpulls-apply: Cloudflare has no narrower
# group for edge certificates, Total TLS or Origin CA. A separate token for a
# separate environment and reviewer list, not a smaller scope.
CERTIFICATES_ZONE_PERMS="$(build_perm_array "zone"   "SSL and Certificates:Edit|SSL and Certificates Write"   "Zone:Read|Zone Read")"
TOKEN_SPECS["terraform-certificates-apply"]="$(cat <<JSON
{
  "name": "terraform-certificates-apply",
  "policies": [
    {
      "effect": "allow",
      "permission_groups": $CERTIFICATES_ZONE_PERMS,
      "resources": {
        "$ACCOUNT_RESOURCE": {
          "$ZONE_RESOURCE": "*"
        }
      }
    }
  ]
}
JSON
)"

# 10. terraform-zone-apply
ZONE_PERMS="$(build_perm_array "zone" \
  "DNS:Edit|DNS Write" \
  "Zone:Edit|Zone Write" \
  "Zone DNS Settings:Edit|Zone DNS Settings Write|DNS Settings Write" \
  "Zone Settings:Edit|Zone Settings Write")"
TOKEN_SPECS["terraform-zone-apply"]="$(cat <<JSON
{
  "name": "terraform-zone-apply",
  "policies": [
    {
      "effect": "allow",
      "permission_groups": $ZONE_PERMS,
      "resources": {
        "$ACCOUNT_RESOURCE": {
          "$ZONE_RESOURCE": "*"
        }
      }
    }
  ]
}
JSON
)"

# 11. terraform-tags-apply
TAGS_ACCT_PERMS="$(get_tagging_write_perms account)"
TAGS_ZONE_PERMS="$(get_tagging_write_perms zone)"
if [[ "$(jq 'length' <<<"$TAGS_ACCT_PERMS")" -eq 0 ]]; then
  echo "[WARNING] No Resource Tagging write permission group in the catalogue - terraform-tags-apply cannot be provisioned. Check the group names under Account API Tokens in the dashboard." >&2
  TOKEN_SPECS["terraform-tags-apply"]=""
else
  if [[ "$(jq 'length' <<<"$TAGS_ZONE_PERMS")" -eq 0 ]]; then
    echo "[WARNING] No zone-scoped Resource Tagging write group found - terraform-tags-apply will be account-scoped only, and tagging zones may be refused." >&2
  fi
  TOKEN_SPECS["terraform-tags-apply"]="$(jq -n --argjson acct "$TAGS_ACCT_PERMS" --argjson zone "$TAGS_ZONE_PERMS" --arg account "$ACCOUNT_RESOURCE" --arg zones "$ZONE_RESOURCE" '{
    name: "terraform-tags-apply",
    policies: (
      [{effect: "allow", permission_groups: $acct, resources: {($account): "*"}}]
      + (if ($zone | length) > 0
         then [{effect: "allow", permission_groups: $zone, resources: {($account): {($zones): "*"}}}]
         else [] end)
    )
  }')"
fi

# Execution & Token Generation
TOKEN_NAMES=(
  "terraform-plan"
  "terraform-accountgovernance-apply"
  "terraform-aigateway-apply"
  "terraform-certificates-apply"
  "terraform-d1-apply"
  "terraform-deviceposture-apply"
  "terraform-devices-apply"
  "terraform-dns-apply"
  "terraform-gateway-apply"
  "terraform-loadbalancing-apply"
  "terraform-logpush-apply"
  "terraform-notifications-apply"
  "terraform-originpulls-apply"
  "terraform-pages-apply"
  "terraform-r2-apply"
  "terraform-tags-apply"
  "terraform-tunnels-apply"
  "terraform-turnstile-apply"
  "terraform-waf-apply"
  "terraform-wan-apply"
  "terraform-workers-apply"
  "terraform-zerotrust-apply"
  "terraform-zone-apply"
)

if [[ "$ONLY_TOKEN" != "all" ]]; then
  # Accept the environment's own name for a token too (terraform-prod-dns-apply
  # for terraform-dns-apply), unless it is already a base name.
  if [[ -n "$TOKEN_ENVIRONMENT" && -z "${TOKEN_SPECS[$ONLY_TOKEN]+x}" \
        && "$ONLY_TOKEN" == "terraform-${TOKEN_ENVIRONMENT}-"* ]]; then
    ONLY_TOKEN="terraform-${ONLY_TOKEN#"terraform-${TOKEN_ENVIRONMENT}-"}"
  fi
  # By name rather than by spec: terraform-tags-apply is a real token whose spec
  # can be empty, and that is reported when it is provisioned, not as a typo.
  known=false
  for t in "${TOKEN_NAMES[@]}"; do
    if [[ "$t" == "$ONLY_TOKEN" ]]; then known=true; fi
  done
  if [[ "$known" != true ]]; then
    echo "[ERROR] Unknown token name '$ONLY_TOKEN'. Valid token names are:" >&2
    for t in "${TOKEN_NAMES[@]}"; do echo "  - $t" >&2; done
    exit 1
  fi
  TARGET_TOKENS=("$ONLY_TOKEN")
else
  TARGET_TOKENS=("${TOKEN_NAMES[@]}")
fi

if [[ -n "$TOKEN_ENVIRONMENT" ]]; then
  kept=()
  for t in "${TARGET_TOKENS[@]}"; do
    skip=false
    for p in "${PLATFORM_ONLY_TOKENS[@]}"; do
      if [[ "$p" == "$t" ]]; then skip=true; fi
    done
    if [[ "$skip" == true ]]; then
      echo "Skipping $t: account-level only, not part of an environment's set."
    else
      kept+=("$t")
    fi
  done
  if [[ ${#kept[@]} -eq 0 ]]; then
    echo "[ERROR] Nothing to provision for environment '$TOKEN_ENVIRONMENT'." >&2
    exit 1
  fi
  TARGET_TOKENS=("${kept[@]}")
fi

# With TOKEN_ACCOUNT, only what that folder runs: a write token for a layer with
# no <layer>.tfvars there has no environment to go in, and would sit unused at
# Cloudflare. The plan token is always needed; tags is one per account.
if [[ -n "$SCOPE_DIR" ]]; then
  kept=()
  for t in "${TARGET_TOKENS[@]}"; do
    layer="${TOKEN_LAYER[$t]:-}"
    if [[ -z "$layer" || "$layer" == "tags" || -f "$SCOPE_DIR/$layer.tfvars" ]]; then
      kept+=("$t")
    else
      echo "Skipping $t: no $layer.tfvars in $SCOPE_DIR."
    fi
  done
  if [[ ${#kept[@]} -eq 0 ]]; then
    echo "[ERROR] Nothing to provision for $SCOPE_DIR." >&2
    exit 1
  fi
  TARGET_TOKENS=("${kept[@]}")
fi

echo "Tokens to provision:"
for t in "${TARGET_TOKENS[@]}"; do
  echo "  - $(display_name "$t")"
done
echo

if [[ "$DRY_RUN" == "1" ]]; then
  echo "--- DRY RUN DETAILS ---"
  for t in "${TARGET_TOKENS[@]}"; do
    echo "[$(display_name "$t") Payload]:"
    if [[ -z "${TOKEN_SPECS[$t]}" ]]; then
      echo "  (none - no matching permission group in the catalogue, see the warning above)"
    else
      echo "${TOKEN_SPECS[$t]}" | jq --arg name "$(display_name "$t")" '.name = $name'
    fi
    echo
  done
  echo "Dry run complete. No tokens were created and no CSV file was written."
  exit 0
fi

mkdir -p "$(dirname "$CSV_PATH")"
touch "$CSV_PATH"
chmod 600 "$CSV_PATH"
echo "Token Name,Token ID,Token Value,Scope,Created At" > "$CSV_PATH"

TIMESTAMP="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
CREATED_COUNT=0
FAILED_COUNT=0
CREATED_SPECS=()

for spec_name in "${TARGET_TOKENS[@]}"; do
  payload="${TOKEN_SPECS[$spec_name]}"
  token_name="$(display_name "$spec_name")"
  echo -n "Provisioning token: ${token_name}... "

  if [[ -z "$payload" ]]; then
    echo "SKIPPED"
    echo "[ERROR] ${token_name} has no permission groups to grant - see the warning printed when the catalogue was loaded." >&2
    FAILED_COUNT=$((FAILED_COUNT + 1))
    continue
  fi

  payload="$(jq --arg name "$token_name" '.name = $name' <<<"$payload")"

  RESPONSE="$(curl -sS -X POST "${API_BASE}/accounts/${ACCOUNT_ID}/tokens" \
    -H "Authorization: Bearer ${AUTH_TOKEN}" \
    -H "Content-Type: application/json" \
    --data "$payload")"

  REQ_SUCCESS="$(echo "$RESPONSE" | jq -r '.success // false')"

  if [[ "$REQ_SUCCESS" == "true" ]]; then
    TOKEN_ID="$(echo "$RESPONSE" | jq -r '.result.id')"
    TOKEN_VALUE="$(echo "$RESPONSE" | jq -r '.result.value')"
    
    SCOPE_SUMMARY="Account: ${ACCOUNT_ID}; Environment: $(gh_environment "$spec_name")"
    
    echo "\"${token_name}\",\"${TOKEN_ID}\",\"${TOKEN_VALUE}\",\"${SCOPE_SUMMARY}\",\"${TIMESTAMP}\"" >> "$CSV_PATH"
    echo "SUCCESS (ID: ${TOKEN_ID})"
    CREATED_COUNT=$((CREATED_COUNT + 1))
    CREATED_SPECS+=("$spec_name")
  else
    echo "FAILED"
    echo "[ERROR] API response for ${token_name}:" >&2
    echo "$RESPONSE" | jq '.errors' >&2
    FAILED_COUNT=$((FAILED_COUNT + 1))
  fi
done

echo
echo "======================================================================"
echo " Provisioning Summary"
echo "======================================================================"
echo "Tokens Created: $CREATED_COUNT"
echo "Tokens Failed:  $FAILED_COUNT"
echo "CSV Export:     $CSV_PATH"
echo

cat <<EOF
SECURITY WARNING & NEXT STEPS:
1. Token secrets have been saved to: $CSV_PATH
   Permissions on this file have been set to 0600 (owner read/write only).

2. Upload each token into its corresponding GitHub Environment Secret, typing
   the value at the prompt so it stays out of shell history. These tokens are
   for: ${TOKEN_ENVIRONMENT:-the platform scope (account level)}.
EOF
if [[ -z "$TOKEN_ACCOUNT" ]]; then
  echo "   Replace <account_name> with the account directory name in deployment/accounts/,"
  echo "   and skip any environment that does not exist: only layers with a <layer>.tfvars"
  echo "   in that folder get one."
fi
echo
for t in "${CREATED_SPECS[@]}"; do
  printf '   gh secret set CLOUDFLARE_API_TOKEN --repo <owner/repo> --env %-45s (%s)\n' \
    "$(gh_environment "$t")" "$(display_name "$t")"
done
cat <<EOF

   Not created here - make these by hand where the folder has the layer (scopes
   in VARIABLES_AND_SECRETS.md): bulk_redirects, lists, rules.

   Every token is account-owned and reaches the whole account, not just the
   scope it was made for: what keeps scopes apart is which GitHub Environment
   holds it and who must approve the apply.

3. IMPORTANT: Once imported into GitHub Secrets, PERMANENTLY
   DELETE the CSV file. If any token is exposed, rotate it immediately in the
   Cloudflare Dashboard or via the API.

4. Delete the API Token used to run this script after use, as it has access to manage all tokens created.
EOF
