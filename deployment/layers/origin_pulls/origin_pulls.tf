# Authenticated Origin Pulls: the client certificate the Cloudflare edge
# presents to the origin, zone-wide and per hostname.
#
# Kept out of the zones layer: its state holds private keys, and its token must
# not hold Zone:Edit or DNS:Edit (see providers.tf).
module "origin_pulls" {
  source  = "CloudflareLandingZone/lz-authenticated-origin-pulls/cloudflare"
  version = "1.0.0"

  for_each = local.origin_pulls

  zone_id   = data.cloudflare_zone.this[each.key].zone_id
  zone_name = each.value.domain_name

  enabled               = each.value.enabled
  zone_certificate      = each.value.zone_certificate
  hostname_certificates = each.value.hostname_certificates
  hostnames             = each.value.hostnames

  origin_pull_ca_certificate = each.value.origin_pull_ca_certificate
}
