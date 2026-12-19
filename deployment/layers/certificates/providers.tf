# The token is read from CLOUDFLARE_API_TOKEN. Never put it in a .tf or .tfvars.
#
# Minimum token scope for this layer, at zone scope:
#   SSL and Certificates:Edit   Universal SSL, Total TLS, certificate packs,
#                               custom certificates and Origin CA certificates
#                               all sit behind this one grant
#   Zone:Read                   so data.cloudflare_zone can resolve a zone key
#                               to its ID, plan and custom certificate quota
#
# NOT Zone:Edit or DNS:Edit: whoever can both choose the certificate a
# hostname serves and repoint the hostname can impersonate it end to end.
#
# The origin_pulls token holds the same grant; Cloudflare has no narrower
# permission group.
#
# Custom certificate material does not come through this token. It arrives as
# TF_VAR_custom_certificates. See variables.tf.
provider "cloudflare" {}
