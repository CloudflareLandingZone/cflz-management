# The ruleset takes list names from the variable, not from list module outputs,
# so preflight.tf can check the whole configuration at plan time.
module "bulk_redirect_lists" {
  source  = "CloudflareLandingZone/lz-bulk-redirect-list/cloudflare"
  version = "1.0.0"

  for_each = local.bulk_redirect_lists

  # Bulk Redirect Lists are account-scoped. Each row carries its own hostname, so
  # no zone is involved anywhere in this layer.
  account_id = var.cloudflare_account_id

  name        = each.value.name
  description = each.value.description

  # False by default: Terraform owns the container, the pipeline loads the rows.
  # True means Cloudflare replaces the whole list on every apply.
  manage_items      = each.value.manage_items
  items             = each.value.items
  max_managed_items = each.value.max_managed_items
}

module "bulk_redirect_ruleset" {
  source  = "CloudflareLandingZone/lz-bulk-redirect-ruleset/cloudflare"
  version = "1.0.0"

  account_id = var.cloudflare_account_id
  name       = var.ruleset_name

  # Ordered. Cloudflare stops at the first rule that redirects.
  rules = local.bulk_redirect_rules

  # A rule naming a list that does not exist yet is rejected at apply time.
  depends_on = [module.bulk_redirect_lists]
}
