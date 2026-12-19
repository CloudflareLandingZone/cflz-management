# Zone key -> zone ID, without reading the zones layer's state.
#
# Only zones named by a Worker's route or custom domain are read, so Workers
# with no triggers can be planned without credentials.

data "cloudflare_zone" "this" {
  for_each = local.referenced_zones

  filter = {
    name = each.value.domain_name
    account = {
      id = var.cloudflare_account_id
    }
  }
}
