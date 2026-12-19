# The token is read from CLOUDFLARE_API_TOKEN. Never put it in a .tf or .tfvars.
#
# Minimum token scope for this layer: Zone:Edit, DNS:Edit, Zone Settings:Edit.
#
# Bot management adds Bot Management:Edit.
#
# manage_zone_subscriptions (or a per-zone manage_subscription) additionally
# needs Billing:Read and Billing:Write. Use a separate token for that run rather
# than adding billing rights to the routine pipeline token.
provider "cloudflare" {}
