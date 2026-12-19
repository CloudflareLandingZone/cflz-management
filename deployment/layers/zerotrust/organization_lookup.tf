# The account's existing Zero Trust organization. Lets the layer adopt a team
# name chosen in the dashboard, and feeds the team-name-change guard in
# preflight.tf.
#
# Also the layer's bootstrap check: on an account that has never enabled Zero
# Trust this data source fails the plan with Cloudflare's own error, before any
# precondition in preflight.tf runs. The provider's
# cloudflare_zero_trust_organization creates with PUT, not POST, so Terraform
# cannot create an organization. Choose the team name once, out of band:
#
#   Dashboard: Zero Trust, then Settings, then Custom Pages. Cloudflare asks for
#   the team name the first time the section is opened.
#
#   API: POST https://api.cloudflare.com/client/v4/accounts/<account_id>/access/organizations
#        {"name": "Yourorg Internal Applications", "auth_domain": "yourorg.cloudflareaccess.com"}
#
# Then set zero_trust_team_name to match. GETTING_STARTED.md has the same steps.
data "cloudflare_zero_trust_organization" "this" {
  account_id = var.cloudflare_account_id
}
