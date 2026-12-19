# Account: account_a - account-scoped Cloudflare Lists. Consumed by the lists layer only.
#
#   terraform -chdir=layers/lists plan \
#     -var-file=../../accounts/account_a/account.tfvars \
#     -var-file=../../accounts/account_a/lists.tfvars
#
# A list has no effect until a rule references it. The blocklist below is read by
# the `block_listed_ips` WAF baseline, selected in an environment's waf.tfvars.
# They are joined only by name, so renaming one means changing the other.

account_lists = {
  global_ip_blocklist = {
    name         = "yourorg_global_ip_blocklist"
    kind         = "ip"
    description  = "Addresses blocked from every org domain. Maintained operationally, not in Terraform - see lists.tfvars."
    manage_items = false
  }
}
