# Cloudflare Gateway (Secure Web Gateway): the DNS, network and HTTP policies.
# Account-scoped, so one instance per run and no for_each.
module "gateway" {
  source  = "CloudflareLandingZone/lz-gateway/cloudflare"
  version = "1.1.0"

  account_id = var.cloudflare_account_id

  policies = local.gateway_policies

  # Account-level singleton that always exists; imports.tf adopts it rather than
  # letting the first apply overwrite it.
  settings = var.gateway_settings

  # The CA Gateway presents when it decrypts. Accounts start with none; the
  # module generates and activates one and points settings at it.
  inspection_certificate = var.gateway_inspection_certificate

  allow_antivirus_fail_closed     = var.allow_antivirus_fail_closed
  allow_uninspected_http_policies = var.allow_uninspected_http_policies
}
