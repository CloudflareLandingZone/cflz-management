# Zones, their secure baseline of settings, and their DNS records.
#
# Downstream deployments pin a Terraform Registry release instead of the local path:
#   source  = "CloudflareLandingZone/lz-zone-base/cloudflare"
#   version = "1.0.0"
module "zones" {
  source  = "CloudflareLandingZone/lz-zone-base/cloudflare"
  version = "1.0.0"

  for_each = local.zones

  account_id  = var.cloudflare_account_id
  domain_name = each.value.domain_name

  zone_type = each.value.zone_type
  paused    = each.value.paused

  ssl_mode         = each.value.ssl_mode
  min_tls_version  = each.value.min_tls_version
  tls_1_3          = each.value.tls_1_3
  always_use_https = each.value.always_use_https
  zone_settings    = each.value.zone_settings
  dnssec           = each.value.dnssec

  dns_records = each.value.dns_records
}

# Zone tier and zone-level bot posture.
#
# Split from zone_base due to varying subscription plans.
module "zone_rules" {
  source  = "CloudflareLandingZone/lz-zone-rules/cloudflare"
  version = "1.0.0"

  for_each = local.zones

  zone_id   = module.zones[each.key].zone_id
  zone_tier = each.value.zone_tier

  manage_subscription    = each.value.manage_subscription
  subscription_frequency = var.default_subscription_frequency

  bot_management = each.value.bot_management
}
