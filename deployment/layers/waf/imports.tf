# Adopts each zone's existing http_request_firewall_managed entry point.
# Cloudflare creates one on every paid-plan zone, and creating a second fails.
data "cloudflare_rulesets" "this" {
  for_each = local.zones_with_managed_rulesets

  zone_id = data.cloudflare_zone.this[each.key].id
}

import {
  for_each = {
    for key, ruleset_id in local.existing_managed_entrypoints : key => ruleset_id
    if ruleset_id != null
  }

  to = module.waf[each.key].cloudflare_ruleset.managed[0]
  id = "zones/${data.cloudflare_zone.this[var.waf_policies[each.key].zone_key].id}/${each.value}"
}

# Adopts existing account entry points (e.g. created in the dashboard): creating
# a second fails, so it is imported and its rules replaced on the first apply.
data "cloudflare_rulesets" "account" {
  count = var.account_waf_enabled ? 1 : 0

  account_id = var.cloudflare_account_id
}

import {
  # Only when the module will declare the entry point, or the import has no target
  for_each = {
    for phase, ruleset_id in local.existing_account_entrypoints : phase => ruleset_id
    if phase == "http_request_firewall_custom" && ruleset_id != null && length(local.account_waf_custom_rules) > 0
  }

  to = module.account_waf[0].cloudflare_ruleset.custom_entrypoint[0]
  id = "accounts/${var.cloudflare_account_id}/${each.value}"
}

import {
  for_each = {
    for phase, ruleset_id in local.existing_account_entrypoints : phase => ruleset_id
    if phase == "http_request_firewall_managed" && ruleset_id != null && length(local.account_waf_managed_rulesets) > 0
  }

  to = module.account_waf[0].cloudflare_ruleset.managed_entrypoint[0]
  id = "accounts/${var.cloudflare_account_id}/${each.value}"
}
