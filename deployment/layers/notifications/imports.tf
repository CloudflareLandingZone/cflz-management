# Adopting notification policies and webhooks that already exist.
#
# Cloudflare allows two policies with the same name and alert type, so applying
# over policies created in the dashboard does not fail: it creates a second
# copy, and every alert arrives twice. Check the account before the first apply
# of this layer:
#
#   curl -s -H "Authorization: Bearer $CLOUDFLARE_API_TOKEN" \
#     "https://api.cloudflare.com/client/v4/accounts/<account_id>/alerting/v3/policies" \
#     | jq -r '.result[] | [.id, .alert_type, .name, .enabled] | @tsv'
#
#   curl -s -H "Authorization: Bearer $CLOUDFLARE_API_TOKEN" \
#     "https://api.cloudflare.com/client/v4/accounts/<account_id>/alerting/v3/destinations/webhooks" \
#     | jq -r '.result[] | [.id, .type, .name] | @tsv'
#
# The webhooks response also holds each URL, which for a chat service is the
# credential. Do not paste the full response into a ticket or a pull request.
#
# For anything that matches what notifications.tfvars declares, map each
# logical key to its EXISTING ID in notification_webhook_import_ids or
# notification_policy_import_ids, in the notifications.tfvars that declares it -
# never in this file: every folder that runs this layer runs this code, so an
# ID written here would be imported in all of them. Both import ids are
# "<account_id>/<id>". `import` blocks are resolved at plan time, so the saved
# plan the pipeline applies already carries the import - no `terraform import`
# CLI run and no local init.
#
# Review the plan that adopts them before approving it. It reconciles what is
# at Cloudflare today against notifications.tfvars: a recipient somebody
# added in the dashboard shows up there as a removal, and an adopted webhook
# shows its secret as a change, because Cloudflare never returns one.
#
# A policy that does not match anything declared is left alone - this layer
# never deletes what it does not manage. Delete it in the dashboard, or declare
# and import it first if it should be kept.
#
# An entry is a no-op once its resource is in state, and can be removed after
# the apply that adopts it.
import {
  for_each = var.notification_webhook_import_ids

  to = module.notifications.cloudflare_notification_policy_webhooks.this[each.key]
  id = "${var.cloudflare_account_id}/${each.value}"
}

import {
  # A policy whose zone_keys do not resolve is held back from the module and
  # reported by preflight, so its import would have no target.
  for_each = {
    for key, id in var.notification_policy_import_ids : key => id
    if contains(keys(local.policies), key)
  }

  to = module.notifications.cloudflare_notification_policy.this[each.key]
  id = "${var.cloudflare_account_id}/${each.value}"
}
