# Adopting the Gateway configuration that already exists.
#
# Every account runs this same code, so nothing here names an ID: each block is
# driven by that account's own gateway.tfvars, and is empty where it sets
# nothing. `import` blocks are resolved at plan time, so the saved plan the
# pipeline applies already carries the import - no CLI run and no local init.
# A block whose target is already in state is a no-op, which is what makes it
# safe to leave in place after the apply that adopted the object.
#
# ACCOUNT SETTINGS
# Cloudflare keeps one Gateway configuration per account and it exists from the
# moment Zero Trust is enabled. The provider's "create" for it is a write, so
# applied without an import the first apply would overwrite the live object
# from gateway_settings alone. Its import id is the account ID, which this run
# already knows, so the block below adopts it whenever gateway_settings is set:
# on the first apply that manages it, and as a no-op on every apply after.
#
# Read the first plan after adopting it line by line: it is the one that shows
# what Terraform believes the account looks like. Any field it shows being
# cleared is one to carry into gateway_settings, or confirm unwanted, first.
#
# Stopping management: provider 5.x does not delete this object. Setting
# gateway_settings back to null drops it from state and leaves its last
# configuration at Cloudflare.
import {
  for_each = var.gateway_settings == null ? {} : { (var.cloudflare_account_id) = var.cloudflare_account_id }

  to = module.gateway.cloudflare_zero_trust_gateway_settings.this[each.key]
  id = each.value
}

# POLICIES
# A policy made in the dashboard is not matched by name: applied alongside it,
# this layer creates a second rule, and if the two share a precedence the
# create fails with 409. List the existing ones first:
#
#   curl -s -H "Authorization: Bearer $CLOUDFLARE_API_TOKEN" \
#     "https://api.cloudflare.com/client/v4/accounts/<account_id>/gateway/rules" \
#     | jq -r '.result[] | [.id, .precedence, .filters[0], .name] | @tsv'
#
# For each that matches a policy this layer defines - an account policy or a
# selected baseline - map the policy's `name` to its EXISTING rule ID in
# gateway_policy_import_ids, in that account's gateway.tfvars. The module keys
# policies by name (case and surrounding whitespace ignored), which is why the
# map is keyed by name rather than by gateway_policies key. A name that matches
# no defined policy fails the plan. The import id is "<account_id>/<rule_id>".
# An entry can be removed after the apply that adopts it.
import {
  for_each = var.gateway_policy_import_ids

  to = module.gateway.cloudflare_zero_trust_gateway_policy.this[lower(trimspace(each.key))]
  id = "${var.cloudflare_account_id}/${each.value}"
}

# INSPECTION CERTIFICATE
# Not imported. A certificate is not a singleton - the module generates a new
# one - and adopting an existing one into it would be unsafe: the module always
# activates its certificate and validity_period_days is fixed at creation, so a
# mismatch replaces the root every device trusts. An account whose CA is already
# active names it with gateway_settings.certificate.id and leaves
# gateway_inspection_certificate null.
#
# LISTS, DLP PROFILES AND DNS LOCATIONS
# Not covered here: this layer creates its own and never looks for one made in
# the dashboard. Check for one of the same name before the first apply, and
# retire the dashboard copy once no dashboard rule reads it.
