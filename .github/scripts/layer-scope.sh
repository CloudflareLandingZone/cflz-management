#!/usr/bin/env bash

# layer-scope.sh - which folders of an account a layer may run in, from its scope.tf.
#
#   bash .github/scripts/layer-scope.sh <layer dir>
#
# Prints one word:
#   any       no scope.tf. The layer runs in every folder that holds its <layer>.tfvars.
#   platform  the account folder only. Its tfvars in an environment folder is an error.
#   single    any one folder of an account, the account folder or an environment,
#             but never two.
#
# Any other value, or a scope.tf that sets none, exits 1 with the reason on
# stderr. Every reader of scope.tf goes through this script, so none of them
# can mistake a value it does not know for "runs anywhere".

set -euo pipefail

layer_dir="${1:?usage: layer-scope.sh <layer dir>}"
f="$layer_dir/scope.tf"

if [[ ! -f "$f" ]]; then
  echo any
  exit 0
fi

# `|| true`: a scope.tf with no assignment is reported below, not by pipefail.
scope="$(grep -oE '^[[:space:]]*deployment_scope[[:space:]]*=[[:space:]]*"[^"]*"' "$f" \
  | sed -E 's/.*"([^"]*)"$/\1/' | head -n1 || true)"

case "$scope" in
  platform | single) echo "$scope" ;;
  *)
    echo "ERROR: $f must set deployment_scope = \"platform\" or \"single\", got '${scope:-nothing}'." >&2
    echo "       Delete the file to let the layer run in any folder." >&2
    exit 1
    ;;
esac
