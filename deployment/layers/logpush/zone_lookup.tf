# Zone key -> zone ID, without reading the zones layer's state. Only zones a
# zone-scoped job names are read (local.referenced_zones).
data "cloudflare_zone" "this" {
  for_each = local.referenced_zones

  filter = {
    name = each.value.domain_name
    account = {
      id = var.cloudflare_account_id
    }
  }
}
