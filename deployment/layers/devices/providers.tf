# The token is read from CLOUDFLARE_API_TOKEN. Never put it in a .tf or .tfvars.
#
# Minimum token scope for this layer, at account level:
#   Zero Trust:Edit   (the API refers to the same grant as Zero Trust Write)
#
# Device settings, device profiles and Local Domain Fallback all sit behind
# that one grant - the same one the gateway and device_posture tokens hold.
# Cloudflare has no narrower permission group for client configuration.
provider "cloudflare" {}
