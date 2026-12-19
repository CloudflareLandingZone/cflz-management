# tflint-ignore-file: terraform_unused_declarations

# Apply tier, read by .github/scripts/tf-matrix.sh. Nothing in Terraform
# consumes this local.
#
# Tier numbers match the apply workflow's job names and the READMEs: tier 1
# applies first. A layer whose tier is derivable carries no tier.tf: creating
# zones puts a layer in tier 2, resolving one with data "cloudflare_zone" puts
# it in tier 3.
#
# Tier 1, alone: every later layer's token is authorised against the account
# permissions and resource groups set here, a dependency no Terraform reference
# can express.
locals {
  apply_tier = 1
}
