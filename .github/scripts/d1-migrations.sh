#!/usr/bin/env bash

# d1-migrations.sh <layer_dir>
#
# Applies the committed SQL migrations to the D1 databases the d1 layer has just
# created or adopted. The d1 layer applies in tier 2, ahead of the workers layer,
# so the schema is in place before any Worker that reads it is deployed.
#
#   $ CLOUDFLARE_API_TOKEN=... CLOUDFLARE_ACCOUNT_ID=... \
#       .github/scripts/d1-migrations.sh deployment/layers/d1
#
# Migrations are ordered, one-way changes, which Terraform's desired-state model
# cannot express. The layer owns the database; the schema is applied here
# against the database_id the layer outputs. wrangler records the files it has
# run in a `d1_migrations` table in each database, so a re-run is a no-op.
#
# WHERE THE FILES LIVE
# --------------------
#   deployment/layers/d1/migrations/<database_key>/0001_initial_schema.sql
#
# <database_key> is the logical key from `d1_databases` in an account tree, the
# same key a workers-layer binding uses. Migrations live in the layer, like
# Worker source, so every account running the workload gets the same schema.
# An account that does not declare the key is untouched.
#
# THE FILE NAMES ARE THE ORDER
# ----------------------------
# wrangler sorts by the number at the front of the name and records the file name
# it applied, so:
#   * A name is permanent. Renaming an applied migration makes wrangler apply it
#     again under its new name, against a database that already has the change.
#   * Editing an applied migration does nothing at all - the name is already in
#     d1_migrations - and leaves the file describing a schema that was never
#     created. Add a migration instead.
#
# WHAT IT DOES TO THE DATABASE
# ----------------------------
# Everything is validated before anything is applied, and each database is
# applied separately so a failure on one does not leave a second half-migrated.
# D1 has no snapshots to roll back to.
#
# Reads from the environment:
#   CLOUDFLARE_API_TOKEN    token holding D1 edit on this account. Required.
#   CLOUDFLARE_ACCOUNT_ID   the account the databases live in. Required.
#   CLOUDFLARE_API_BASE_URL wrangler's API root. The pipeline points this at
#                           cf-api-throttle.py so these calls are paced with the
#                           rest of the run; unset, wrangler goes straight to
#                           Cloudflare.
#   DRY_RUN                 1 = list what would be applied and apply nothing.
#   MIGRATIONS_DIR          directory inside the layer holding the per-database
#                           directories. Defaults to "migrations".

set -euo pipefail

LAYER_DIR="${1:?usage: d1-migrations.sh <layer_dir>}"
MIGRATIONS_DIR="${MIGRATIONS_DIR:-migrations}"
DRY_RUN="${DRY_RUN:-0}"

# Pinned so a wrangler major release cannot change flag behaviour.
WRANGLER="npx --yes wrangler@4"

# Nothing here needs Cloudflare's usage telemetry, and a CI runner cannot answer
# the prompt that asks about it.
export WRANGLER_SEND_METRICS=false

[[ -d "$LAYER_DIR" ]] || { echo "no such layer directory: $LAYER_DIR" >&2; exit 1; }
: "${CLOUDFLARE_API_TOKEN:?CLOUDFLARE_API_TOKEN is not set}"
: "${CLOUDFLARE_ACCOUNT_ID:?CLOUDFLARE_ACCOUNT_ID is not set}"

for tool in jq terraform; do
  command -v "$tool" >/dev/null || { echo "$tool is not on PATH" >&2; exit 1; }
done

# wrangler resolves a relative migrations_dir against the directory its config
# file is in, so the generated config has to live in the layer. Removed on the
# way out, including on failure.
cleanup() { rm -f "$LAYER_DIR"/.d1-migrations-*.json; }
trap cleanup EXIT
cleanup

# ---------------------------------------------------------------------------
# Which databases, and which directory feeds each.
# ---------------------------------------------------------------------------
if ! databases_json="$(terraform -chdir="$LAYER_DIR" output -json d1_databases 2>/dev/null)"; then
  echo "$LAYER_DIR has no d1_databases output - nothing to migrate"
  exit 0
fi

if [[ "$(jq -r 'length' <<<"$databases_json")" == "0" ]]; then
  echo "no D1 databases in the layer output - nothing to migrate"
  exit 0
fi

# key<TAB>database_id<TAB>name
mapfile -t rows < <(jq -r 'to_entries[] | [.key, .value.database_id, .value.name] | @tsv' <<<"$databases_json")

declare -a MIGRATE_KEYS=() MIGRATE_IDS=() MIGRATE_NAMES=() MIGRATE_DIRS=()
declare -A DECLARED_KEYS=()

shopt -s nullglob

for row in "${rows[@]}"; do
  IFS=$'\t' read -r db_key db_id db_name <<<"$row"
  DECLARED_KEYS["$db_key"]=1

  dir="$LAYER_DIR/$MIGRATIONS_DIR/$db_key"

  if [[ ! -d "$dir" ]]; then
    echo "::notice::$db_key ($db_name) has no migrations directory at $dir - skipping"
    continue
  fi

  files=("$dir"/*.sql)
  if [[ ${#files[@]} -eq 0 ]]; then
    echo "::notice::$db_key ($db_name) has no .sql files in $dir - skipping"
    continue
  fi

  MIGRATE_KEYS+=("$db_key")
  MIGRATE_IDS+=("$db_id")
  MIGRATE_NAMES+=("$db_name")
  MIGRATE_DIRS+=("$dir")
done

# ---------------------------------------------------------------------------
# Validate everything before applying anything.
# ---------------------------------------------------------------------------
problems=0

# A directory with no matching database would otherwise be skipped silently.
for dir in "$LAYER_DIR/$MIGRATIONS_DIR"/*/; do
  orphan="$(basename "$dir")"
  if [[ -z "${DECLARED_KEYS[$orphan]:-}" ]]; then
    echo "::error::$MIGRATIONS_DIR/$orphan names no database in this account's d1_databases - its migrations never run. Declared keys: ${!DECLARED_KEYS[*]}"
    problems=$((problems + 1))
  fi
done

for i in "${!MIGRATE_KEYS[@]}"; do
  db_key="${MIGRATE_KEYS[$i]}"
  dir="${MIGRATE_DIRS[$i]}"

  declare -A seen_sequence=()
  count=0
  db_problems=0

  for file in "$dir"/*.sql; do
    name="$(basename "$file")"
    count=$((count + 1))

    # wrangler orders by the leading number and records the whole file name.
    # Four zero-padded digits so `ls` and wrangler agree on the order past
    # migration ten.
    if [[ ! "$name" =~ ^[0-9]{4}_[A-Za-z0-9._-]+\.sql$ ]]; then
      echo "::error::$db_key: $name is not named <0000>_<description>.sql - wrangler orders migrations by that number"
      problems=$((problems + 1))
      db_problems=$((db_problems + 1))
      continue
    fi

    sequence="${name%%_*}"
    if [[ -n "${seen_sequence[$sequence]:-}" ]]; then
      echo "::error::$db_key: $name and ${seen_sequence[$sequence]} share the number $sequence - the order between them is whatever the filesystem says"
      problems=$((problems + 1))
      db_problems=$((db_problems + 1))
    fi
    seen_sequence["$sequence"]="$name"

    # An empty file is recorded as applied, burning its number.
    if [[ ! -s "$file" ]] || ! grep -qE '[^[:space:]]' "$file"; then
      echo "::error::$db_key: $name is empty - wrangler would record it as applied and apply nothing"
      problems=$((problems + 1))
      db_problems=$((db_problems + 1))
    fi
  done

  unset seen_sequence
  if [[ $db_problems -eq 0 ]]; then
    echo "ok: $db_key ($count migration file(s) in ${dir#"$LAYER_DIR"/})"
  fi
done

if [[ $problems -gt 0 ]]; then
  echo "::error::$problems migration problem(s) - nothing was applied"
  exit 1
fi

if [[ ${#MIGRATE_KEYS[@]} -eq 0 ]]; then
  echo "no database has migrations - nothing to apply"
  exit 0
fi

# Warned, not refused: removing data can be a legitimate migration, but D1
# cannot be rolled back.
for i in "${!MIGRATE_KEYS[@]}"; do
  db_key="${MIGRATE_KEYS[$i]}"
  destructive="$(grep -rniE '(DROP[[:space:]]+(TABLE|INDEX|VIEW|COLUMN)|TRUNCATE|DELETE[[:space:]]+FROM)' \
    "${MIGRATE_DIRS[$i]}" --include='*.sql' || true)"
  if [[ -n "$destructive" ]]; then
    echo "::warning::$db_key has migrations that remove data. D1 cannot be rolled back:"
    sed 's|^.*/||; s/^/  /' <<<"$destructive"
  fi
done

# ---------------------------------------------------------------------------
# Apply.
# ---------------------------------------------------------------------------
verb="applying"
[[ "$DRY_RUN" == "1" ]] && verb="listing (DRY RUN, nothing will be applied)"
echo "$verb migrations for ${#MIGRATE_KEYS[@]} database(s)"

for i in "${!MIGRATE_KEYS[@]}"; do
  db_key="${MIGRATE_KEYS[$i]}"
  db_id="${MIGRATE_IDS[$i]}"
  db_name="${MIGRATE_NAMES[$i]}"

  # wrangler only migrates a database its config file declares. Generated from
  # Terraform output rather than committed, so database_id cannot go stale.
  config="$LAYER_DIR/.d1-migrations-$db_key.json"
  jq -n \
    --arg name "d1-migrations-$db_key" \
    --arg database_name "$db_name" \
    --arg database_id "$db_id" \
    --arg migrations_dir "$MIGRATIONS_DIR/$db_key" \
    '{
      name: $name,
      d1_databases: [
        {
          binding: "DB",
          database_name: $database_name,
          database_id: $database_id,
          migrations_dir: $migrations_dir
        }
      ]
    }' >"$config"

  echo "::group::$db_key ($db_name)"

  # wrangler matches the name against database_name in the config above; the
  # config's database_id pins it to the database this layer created.
  if [[ "$DRY_RUN" == "1" ]]; then
    $WRANGLER d1 migrations list "$db_name" --config "$config" --remote
  else
    $WRANGLER d1 migrations apply "$db_name" --config "$config" --remote
  fi

  echo "::endgroup::"

  rm -f "$config"
done

echo "D1 migrations complete for ${#MIGRATE_KEYS[@]} database(s)"
