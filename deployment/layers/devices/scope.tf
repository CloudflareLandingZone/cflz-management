# tflint-ignore-file: terraform_unused_declarations

# Deployment scope, read by .github/scripts/tf-matrix.sh. Nothing in Terraform
# consumes this local. "platform" means the layer runs once per account, from
# the account folder, and its tfvars in an environment folder fails the run.
# A layer with no scope.tf runs wherever its <layer>.tfvars sits.
#
# Device settings and the default device profile exist once per account.
locals {
  deployment_scope = "platform"
}
