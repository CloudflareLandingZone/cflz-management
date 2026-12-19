# tflint-ignore-file: terraform_unused_declarations

# Deployment scope, read by .github/scripts/layer-scope.sh. Nothing in Terraform
# consumes this local. "single" means the layer may run in any one folder of an
# account, the account folder or an environment, but never in two.
# A layer with no scope.tf runs wherever its <layer>.tfvars sits.
#
# Bulk Redirects live in the account's one http_request_redirect entry-point
# ruleset, which each state replaces whole, so two states would erase each
# other's rules. It is not platform-only because it needs the zones of the
# folder it runs in.
locals {
  deployment_scope = "single"
}
