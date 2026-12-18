# Cloudflare Tunnel: outbound-only connectors that publish private origins on
# public hostnames, Cloudflare Mesh nodes that join a private network to the
# rest of the account in both directions, and the private network routes WARP
# clients reach through either.
#
# I kept apart from the zerotrust layer on purpose. Access decides who may reach an
# application; a tunnel decides what is reachable at all. Separate state and a
# separate token mean an Access policy change cannot delete a tunnel, and a
# tunnel change cannot loosen a policy.
#
# One module instance per account. Its ID comes from accounts/<account>/account.tfvars.
#
# Downstream deployments pin a Terraform Registry release instead of the local path:
#   source  = "CloudflareLandingZone/lz-tunnel/cloudflare"
#   version = "1.0.0"
module "tunnel" {
  source  = "CloudflareLandingZone/lz-tunnel/cloudflare"
  version = "2.0.0"

  account_id = var.cloudflare_account_id

  tunnels          = local.tunnels
  mesh_nodes       = local.mesh_nodes
  virtual_networks = local.virtual_networks

  # tunnel_key, mesh_node_key and virtual_network_key -> the names the module works in, resolved in locals.tf.
  routes = local.routes
}
