# CF1 Device Posture
#
# Its own layer rather than part of zerotrust, because two layers consume it:
# Access policies in zerotrust and Gateway policies in gateway both take a
# posture rule's ID.
#
# One module instance per account.
#
# Downstream deployments pin a Terraform Registry release instead of the local path:
#   source  = "CloudflareLandingZone/lz-device-posture/cloudflare"
#   version = "1.0.0"
module "device_posture" {
  source  = "CloudflareLandingZone/lz-device-posture/cloudflare"
  version = "1.0.0"

  account_id = var.cloudflare_account_id

  integrations = local.integrations
  rules        = local.rules
}
