# The token is read from CLOUDFLARE_API_TOKEN. Never put it in a .tf or .tfvars.
#
# Minimum token scope for this layer, at account level:
#   Turnstile:Edit   (the API refers to the same grant as Turnstile Sites Write)
#
# The grant covers widgets only, but reading a widget returns its secret key, so
# even a read-only Turnstile token is sensitive.
provider "cloudflare" {}
