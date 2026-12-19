# Custom DLP profiles, one module instance per profile. Policies name them by
# key. Cloudflare's predefined profiles exist on every account, are not created
# here, and are named by UUID.
module "dlp_profile" {
  source  = "CloudflareLandingZone/lz-dlp-profile/cloudflare"
  version = "1.0.0"

  for_each   = var.gateway_dlp_profiles
  account_id = var.cloudflare_account_id

  name        = each.value.name
  description = each.value.description
  entries     = each.value.entries

  allowed_match_count  = each.value.allowed_match_count
  confidence_threshold = each.value.confidence_threshold
  ocr_enabled          = each.value.ocr_enabled
  ai_context_enabled   = each.value.ai_context_enabled
}
