# Account: account_a, environment: test - WAF policies. Consumed by the waf layer only.
#
#   terraform -chdir=layers/waf plan \
#     -var-file=../../accounts/account_a/account.tfvars \
#     -var-file=../../accounts/account_a/test/zones.tfvars \
#     -var-file=../../accounts/account_a/test/waf.tfvars
#
# A rule is tried here before it goes into ../prod/waf.tfvars. This file has its
# own state and its own apply approval, so a change here cannot touch prod.
# See ../prod/waf.tfvars for the fuller worked example.

waf_policies = {
  primary = {
    zone_key              = "primary"
    baseline_custom_rules = ["block_known_exploit_paths", "block_disallowed_methods"]
    baseline_rate_limits  = ["observe_only"]
  }
}
