# CF1 Device Posture
module "device_posture" {
  source  = "CloudflareLandingZone/lz-device-posture/cloudflare"
  version = "1.0.0"

  account_id = var.cloudflare_account_id

  integrations = local.integrations
  rules        = local.rules
}
