# Role, permission group and resource group names -> IDs.
#
# cloudflare_account_roles is deprecated (`terraform validate` warns) but has no
# replacement for listing roles by name: the singular cloudflare_account_role
# looks up by ID only. When it is removed, members move from roles to inline
# policies, the same permission-group/resource-group pairs `user_groups` builds.
data "cloudflare_account_roles" "this" {
  account_id = var.cloudflare_account_id
}

data "cloudflare_account_permission_groups" "this" {
  account_id = var.cloudflare_account_id
}

data "cloudflare_resource_groups" "this" {
  account_id = var.cloudflare_account_id
}
