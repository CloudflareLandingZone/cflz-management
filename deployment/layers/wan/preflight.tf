resource "terraform_data" "preflight" {
  input = {
    gre_tunnels   = length(var.wan_gre_tunnels)
    ipsec_tunnels = length(var.wan_ipsec_tunnels)
    static_routes = length(var.wan_static_routes)
  }

  lifecycle {
    precondition {
      condition     = length(local.keys_in_both_tunnel_maps) == 0
      error_message = "These keys name both a GRE and an IPsec tunnel: ${join(", ", local.keys_in_both_tunnel_maps)}. Keys must be unique across wan_gre_tunnels and wan_ipsec_tunnels. Rename one."
    }

    precondition {
      condition     = length(local.dangling_tunnel_keys) == 0
      error_message = "tunnel_key does not match any entry in wan_gre_tunnels or wan_ipsec_tunnels: ${join("; ", local.dangling_tunnel_keys)}. Valid keys: ${join(", ", sort(keys(local.tunnel_names_by_key)))}. Use nexthop for a tunnel managed outside this layer."
    }

    precondition {
      condition     = length(local.orphaned_ipsec_psks) == 0
      error_message = "wan_ipsec_tunnel_psks names keys that are not IPsec tunnels in this account: ${join(", ", local.orphaned_ipsec_psks)}. Declared IPsec tunnels: ${join(", ", sort(keys(var.wan_ipsec_tunnels)))}. Fix or remove the key; GRE tunnels take no PSK."
    }

    precondition {
      condition     = length(local.orphaned_bgp_md5_keys) == 0
      error_message = "wan_bgp_md5_keys names keys that run no BGP session: ${join(", ", local.orphaned_bgp_md5_keys)}. Tunnels that peer: ${join(", ", sort(local.bgp_tunnel_keys))}. Set bgp_customer_asn on the tunnel, or drop the key."
    }

    precondition {
      condition     = length(local.tunnels_without_health_checks) == 0
      error_message = "These tunnels have health checks switched off: ${join("; ", local.tunnels_without_health_checks)}. Without them a down tunnel is never withdrawn from the Magic routing table, so there is no failover. Enable them, or set allow_tunnels_without_health_checks = true in layers/wan/defaults.auto.tfvars if the device cannot answer a probe."
    }

    precondition {
      condition     = length(local.default_routes) == 0
      error_message = "These static routes carry the default route: ${join("; ", local.default_routes)}. All traffic without a more specific route would be sent to the customer network. List the prefixes the sites own, or set allow_default_static_route = true in layers/wan/defaults.auto.tfvars if on-premises internet egress is the design."
    }

    precondition {
      condition     = length(local.public_prefix_routes) == 0
      error_message = "These static routes name a prefix outside private address space (RFC 1918, RFC 6598, IPv6 unique-local): ${join("; ", local.public_prefix_routes)}. Advertising public space is Magic Transit, not this layer. Fix the prefix, or set allow_public_static_route_prefixes = true in layers/wan/defaults.auto.tfvars if the customer uses this range privately."
    }

    precondition {
      condition     = length(local.single_tunnel_prefixes) == 0
      error_message = "These prefixes are reachable over exactly one tunnel: ${join(", ", local.single_tunnel_prefixes)}. A single tunnel has no failover. Add a second route down a second tunnel, or set allow_single_tunnel_prefixes = true in layers/wan/defaults.auto.tfvars for a lab or a first-tunnel bring-up."
    }

    precondition {
      condition     = length(local.unmanaged_nexthop_routes) == 0
      error_message = "These static routes name a next hop that belongs to no tunnel in this layer: ${join("; ", local.unmanaged_nexthop_routes)}. Addresses this layer's tunnels present to the customer device: ${join(", ", sort(local.managed_tunnel_addresses))}. The usual cause is Cloudflare's end of the /31 instead of the customer's; Cloudflare accepts it and drops the traffic. Use tunnel_key, or set allow_static_routes_to_unmanaged_nexthops = true in layers/wan/defaults.auto.tfvars for a tunnel managed elsewhere."
    }
  }
}
