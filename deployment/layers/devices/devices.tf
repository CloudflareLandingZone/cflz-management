# Cloudflare One Client (WARP) device configuration: account device settings,
# the default device profile, custom profiles, split tunnels and Local Domain
# Fallback.
module "device_profiles" {
  source  = "CloudflareLandingZone/lz-device-profiles/cloudflare"
  version = "1.0.0"

  account_id = var.cloudflare_account_id

  # Account singleton. Provider 5.23 cannot import it, so every switch is
  # required.
  device_settings = var.device_settings

  # Account singleton, adopted by the import block in imports.tf.
  default_profile = local.default_profile

  custom_profiles = local.custom_profiles
}
