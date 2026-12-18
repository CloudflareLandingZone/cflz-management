# DNS records
#
# Downstream deployments pin a Terraform Registry release instead of the local path:
#   source  = "CloudflareLandingZone/lz-dns-records/cloudflare"
#   version = "1.0.0"
module "dns" {
  source  = "CloudflareLandingZone/lz-dns-records/cloudflare"
  version = "1.0.0"

  for_each = local.zones_with_records

  zone_id     = data.cloudflare_zone.this[each.key].zone_id
  domain_name = each.value.domain_name

  records = each.value.dns_records
}
