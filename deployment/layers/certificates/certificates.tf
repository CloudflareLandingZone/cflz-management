# Edge and origin TLS certificates: Universal SSL, Total TLS, advanced
# certificate packs, uploaded custom certificates and Origin CA certificates.
#
# One module instance per zone.
module "certificates" {
  source  = "CloudflareLandingZone/lz-certificates/cloudflare"
  version = "1.0.0"

  for_each = local.certificates

  zone_id   = data.cloudflare_zone.this[each.key].zone_id
  zone_name = each.value.domain_name

  universal_ssl_enabled       = each.value.universal_ssl
  total_tls                   = each.value.total_tls
  certificate_packs           = each.value.certificate_packs
  custom_certificates         = each.value.custom_certificates
  custom_certificate_material = each.value.custom_certificate_material
  origin_ca_certificates      = each.value.origin_ca_certificates
}
