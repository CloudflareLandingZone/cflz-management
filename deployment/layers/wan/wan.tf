# Cloudflare WAN: the GRE and IPsec tunnels between the customer's sites and
# Cloudflare's edge, and the static routes that decide what goes down them.
module "wan" {
  source  = "CloudflareLandingZone/lz-wan/cloudflare"
  version = "1.0.0"

  account_id = var.cloudflare_account_id

  gre_tunnels   = local.gre_tunnels
  ipsec_tunnels = local.ipsec_tunnels

  # tunnel_key -> tunnel name, and from there to the customer end of the tunnel's /31, resolved in locals.tf.
  static_routes = local.static_routes
}
