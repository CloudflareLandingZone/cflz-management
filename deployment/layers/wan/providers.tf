# The token is read from CLOUDFLARE_API_TOKEN
#
# Minimum token scope for this layer: Account Magic Transit:Edit.
#
# The permission group is named after the older product and covers the whole
# /accounts/<id>/magic/ API surface
#
# It needs no Magic Firewall or account membership permission. It can still
# delete a tunnel or reroute a static route, taking a site off the network, so
# gate its reviewers like account_governance.
provider "cloudflare" {}
