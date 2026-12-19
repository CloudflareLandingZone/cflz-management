# Adopting the Gateway configuration that already exists.
#
# Each block is driven by the account's own gateway.tfvars and is empty where it
# sets nothing. Imports resolve at plan time, so the pipeline's saved plan
# carries them, and a block whose target is already in state is a no-op.
#
# ACCOUNT SETTINGS
# One per account, existing from the moment Zero Trust is enabled. The
# provider's "create" for it is a write, so without this import the first apply
# would overwrite the live object from gateway_settings alone.
#
# Read the first plan after adopting it line by line: any field it shows being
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
# gateway_policy_import_ids, in that account's gateway.tfvars. Keyed by name,
# not gateway_policies key, because the module keys policies by name (case and
# surrounding whitespace ignored). A name that matches no defined policy fails
# the plan. An entry can be removed after the apply that adopts it.
import {
  for_each = var.gateway_policy_import_ids

  to = module.gateway.cloudflare_zero_trust_gateway_policy.this[lower(trimspace(each.key))]
  id = "${var.cloudflare_account_id}/${each.value}"
}

# INSPECTION CERTIFICATE
# Not imported: validity_period_days is fixed at creation, so a mismatch on an
# adopted certificate would replace the root every device trusts. An account
# whose CA is already active names it with gateway_settings.certificate.id and
# leaves gateway_inspection_certificate null.
#
# LISTS, DLP PROFILES AND DNS LOCATIONS
# Not covered here: this layer creates its own and never looks for one made in
# the dashboard. Check for one of the same name before the first apply, and
# retire the dashboard copy once no dashboard rule reads it.
