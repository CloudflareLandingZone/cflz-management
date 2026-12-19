# Adopting Turnstile widgets that already exist.
#
# If a widget already exists and this layer creates its own instead, pages still
# carrying the old sitekey break, and Terraform cannot detect it. Check for
# existing widgets before the first apply of this layer:
#
#   curl -s -H "Authorization: Bearer $CLOUDFLARE_API_TOKEN" \
#     "https://api.cloudflare.com/client/v4/accounts/<account_id>/challenges/widgets" \
#     | jq -r '.result[] | [.sitekey, .name, (.domains | join(","))] | @tsv'
#
# If that returns widgets matching what turnstile.tfvars declares, map each
# logical key to its EXISTING sitekey in turnstile_widget_import_ids, in the
# turnstile.tfvars that declares the widget - never in this file, which every
# folder runs. The import id is "<account_id>/<sitekey>". `import` blocks are
# resolved at plan time, so no `terraform import` CLI run is needed.
#
# Read the first plan after an import before approving it: a hostname somebody
# added in the dashboard shows up there as a removal.
#
# Once a widget is in state its entry can be removed.
#
# Every import below loops only over these opt-in variables, so CI still plans
# this layer offline for accounts that leave them unset. Keep the list exact.
# ci-offline-plan: opt-in-imports turnstile_widget_import_ids
import {
  for_each = var.turnstile_widget_import_ids

  to = module.turnstile.cloudflare_turnstile_widget.this[each.key]
  id = "${var.cloudflare_account_id}/${trimspace(each.value)}"
}
