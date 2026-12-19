# The token is read from CLOUDFLARE_API_TOKEN. Never put it in a .tf or .tfvars.
#
# Minimum token scope for this layer:
#   Account  Notifications:Edit - policies and webhook destinations (the API
#                                 names the same grant Notifications Write)
#   Zone     Zone:Read          - only if a policy names a zone_key, so
#                                 data.cloudflare_zone can resolve it to an ID
#
# Notifications:Edit can redirect any alert to a destination of its choosing,
# or switch a policy off. The plan token's Notifications:Read returns webhook
# URLs, which for a chat service are the credential; secrets are never returned.
provider "cloudflare" {}
