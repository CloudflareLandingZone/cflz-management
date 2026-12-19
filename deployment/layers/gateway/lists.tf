# Zero Trust lists, one module instance per list. Policies name a list by key
# and the layer resolves it to the list's UUID.
module "zerotrust_list" {
  source  = "CloudflareLandingZone/lz-zerotrust-list/cloudflare"
  version = "1.0.0"

  for_each   = var.gateway_lists
  account_id = var.cloudflare_account_id

  name        = each.value.name
  type        = each.value.type
  description = each.value.description
  items       = each.value.items
  max_items   = each.value.max_items
}
