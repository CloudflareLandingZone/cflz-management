# The token is read from CLOUDFLARE_API_TOKEN. Never put it in a .tf or .tfvars.
#
# Minimum token scope for this layer, at account level:
#   Zero Trust:Edit   (the API refers to the same grant as Zero Trust Write)
#
# Cloudflare has no narrower permission group for posture rules or integrations,
# so this is the same grant the gateway layer's token holds.
#
# The third-party credentials an integration connects with do not come through
# this token. They arrive as TF_VAR_device_posture_integration_secrets. See
# variables.tf.
provider "cloudflare" {}
