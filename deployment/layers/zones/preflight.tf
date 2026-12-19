resource "terraform_data" "preflight" {
  input = { zones = length(var.zones) }

  lifecycle {
    precondition {
      condition     = length(local.orphaned_zone_config_keys) == 0
      error_message = "zone_config has entries with no matching zone in var.zones: ${join(", ", local.orphaned_zone_config_keys)}. Valid zone keys: ${join(", ", keys(var.zones))}."
    }

    # Tags are written after the apply by a job that only sees the output, so a
    # bad key would otherwise surface there - after this plan was approved.
    precondition {
      condition     = length(local.resource_tag_problems) == 0
      error_message = "resource_tags in tags.tfvars: ${join("; ", local.resource_tag_problems)}."
    }
  }
}

# A check, not a precondition: managing rate plans is allowed, so this warns
# without failing the plan.
check "zone_subscriptions_change_billing" {
  assert {
    condition     = length(local.subscription_managed_zones) == 0
    error_message = "BILLING: this run manages the Cloudflare rate plan for ${length(local.subscription_managed_zones)} zone(s): ${join("; ", local.subscription_managed_zones)}. Applying moves each zone onto that plan: an upgrade is charged, and a downgrade immediately removes entitlements such as WAF rules, rate limiting and Bot Management. Check every zone_tier and that the token has Billing Write, or set manage_zone_subscriptions = false to leave plans alone."
  }
}
