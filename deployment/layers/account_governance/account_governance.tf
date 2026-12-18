# Account memberships, user groups and group membership.
#
# One module instance per account, because one Cloudflare account is one set of
# people. There is no for_each here: the account is the run, and its ID comes
# from accounts/<account>/account.tfvars.
#
# Downstream deployments pin a Terraform Registry release instead of the local path:
#   source  = "CloudflareLandingZone/lz-account-governance/cloudflare"
#   version = "1.0.0"
module "account_governance" {
  source  = "CloudflareLandingZone/lz-account-governance/cloudflare"
  version = "1.0.0"

  account_id = var.cloudflare_account_id

  members     = local.members
  user_groups = local.user_groups
}
