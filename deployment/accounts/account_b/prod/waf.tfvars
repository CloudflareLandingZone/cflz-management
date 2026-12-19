# Account: account_b, environment: prod - WAF policies. Consumed by the waf layer only.
#
#   terraform -chdir=layers/waf plan \
#     -var-file=../../accounts/account_b/account.tfvars \
#     -var-file=../../accounts/account_b/prod/zones.tfvars \
#     -var-file=../../accounts/account_b/prod/waf.tfvars
#
# Baseline rules are chosen by name from the catalogue in layers/waf/locals.waf.tf. Only genuinely bespoke logic needs a raw expression.

# Corporate egress ranges, overriding the empty default in
# layers/waf/defaults.auto.tfvars. The baseline admin rules below depend on
# them: anything not listed here is treated as untrusted.
waf_trusted_ip_ranges = [
  "198.51.100.0/24",
]

# Replaces the platform list in layers/waf/defaults.auto.tfvars entirely; omit
# it to inherit that list instead.
waf_blocked_countries = ["CN", "RU", "IR", "KP"]

waf_policies = {
  primary = {
    zone_key = "primary"

    baseline_custom_rules = [
      "geoblock_countries",
      "block_admin_from_untrusted",
      "block_known_exploit_paths",
    ]

    # Observe first: this zone has no traffic history to size a limit from.
    baseline_rate_limits = [
      "observe_only",
    ]
  }
}
