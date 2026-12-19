# Account memberships, user groups and group membership. One instance per run;
# the account ID comes from accounts/<account>/account.tfvars.
module "account_governance" {
  source  = "CloudflareLandingZone/lz-account-governance/cloudflare"
  version = "1.0.0"

  account_id = var.cloudflare_account_id

  members     = local.members
  user_groups = local.user_groups
}
