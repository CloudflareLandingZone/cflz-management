# The token is read from CLOUDFLARE_API_TOKEN. Never put it in a .tf or .tfvars.
#
# Minimum token scope for this layer:
#   Account  Cloudflare Tunnel:Edit - tunnels, their remote configuration, private
#                                     network routes and virtual networks
#
# Mesh nodes need one more, and only if mesh_nodes is set:
#   Account  Cloudflare One Connector: WARP Write - the nodes themselves, which
#                                                   Cloudflare Tunnel:Edit does
#                                                   not cover
#
# Public hostnames need two more, and only if an ingress rule names a zone_key:
#   Zone     Zone:Read              - so data.cloudflare_zone can resolve a key to its ID
#   Zone     DNS:Edit               - to write the proxied CNAME that points the
#                                     hostname at the tunnel
#
# No Access or Gateway permissions: this token decides what is reachable, not
# who may reach it.
#
# It can still publish any internal service on a public hostname, route any
# private range to any connector, and fetch the token of any tunnel on the
# account (the connector token endpoint accepts the same permission). Give it
# the same reviewer list as zerotrust.
provider "cloudflare" {}
