# Cloudflare AI Gateway: gateways and their dynamic routes.
#
# Not managed here: the application's base URL, the Run token its callers
# authenticate with, and any BYOK provider keys in Secrets Store. See
# outputs.tf for the endpoints to hand over, and imports.tf before a first
# apply against an account already using AI Gateway.
module "ai_gateway" {
  source  = "CloudflareLandingZone/lz-ai-gateway/cloudflare"
  version = "1.0.0"

  for_each = local.gateways

  account_id = var.cloudflare_account_id
  gateway_id = each.value.gateway_id

  authentication = each.value.authentication
  collect_logs   = each.value.collect_logs
  log_storage    = each.value.log_storage

  cache      = each.value.cache
  rate_limit = each.value.rate_limit
  retries    = each.value.retries

  zero_data_retention = each.value.zero_data_retention
  logpush_public_key  = each.value.logpush_public_key
  secrets_store_id    = each.value.secrets_store_id

  dlp_policies = each.value.dlp_policies
  guardrails   = each.value.guardrails
  spend_limits = each.value.spend_limits

  routes = each.value.routes
}
