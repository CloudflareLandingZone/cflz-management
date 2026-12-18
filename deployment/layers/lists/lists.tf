# Account-scoped Cloudflare Lists, one module instance per list.
#
# Downstream deployments pin a Terraform Registry release instead of the local path:
#   source  = "CloudflareLandingZone/lz-account-list/cloudflare"
#   version = "1.0.0"
module "account_list" {
  source  = "CloudflareLandingZone/lz-account-list/cloudflare"
  version = "1.0.0"

  for_each   = var.account_lists
  account_id = var.cloudflare_account_id

  name        = each.value.name
  kind        = each.value.kind
  description = each.value.description

  manage_items      = each.value.manage_items
  items             = each.value.items
  max_managed_items = each.value.max_managed_items
}
