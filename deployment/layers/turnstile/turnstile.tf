# Cloudflare Turnstile widgets: account-scoped key pairs with hostname lists. The
# pages and backends that use the sitekey and secret are not managed here, so this
# layer cannot verify a form is protected. See outputs.tf for the values to hand
# over, and imports.tf before a first apply.
module "turnstile" {
  source  = "CloudflareLandingZone/lz-turnstile/cloudflare"
  version = "1.0.0"

  account_id = var.cloudflare_account_id

  widgets                = local.widgets
  max_domains_per_widget = var.max_domains_per_widget
}
