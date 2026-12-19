# Layer waf - platform baseline. Auto-loaded from this directory.
#
# Global policy, customer-agnostic. Customer values (real corporate egress
# ranges, regulatory geoblocks) belong in the waf.tfvars of the folder the layer
# runs in, which overrides this file.
#
# Committed: contains no account IDs, tokens or customer names.

# Paths the block_admin_from_untrusted and log_trusted_admin_access baseline rules
# treat as administrative. Matched with `contains`, so "/admin" also covers
# "/admin/config". Add your own admin paths here.
waf_admin_paths = [
  # Generic
  "/admin",
  "/administrator",
  "/phpmyadmin",

  # WordPress
  "/wp-login.php",
  "/wp-admin",

  # Login routes: blocked for any source outside waf_trusted_ip_ranges, so
  # remove these for a public-facing site.
  "/user/login",
  "/user/password",
  "/user/register",
]

# Deliberately empty. Set the real corporate egress ranges in waf.tfvars, not here.
waf_trusted_ip_ranges = []

# Platform geoblock list for the geoblock_countries baseline rule. It blocks
# nothing on its own: a policy must select that rule. A waf.tfvars that sets
# its own waf_blocked_countries replaces this list outright rather than merging.
#
# Review it regularly against threat intelligence and current conflicts.
#
# Last reviewed: November 2026.
waf_blocked_countries = [
  "AF", # Afghanistan
  "BY", # Belarus
  "CU", # Cuba
  "CD", # Democratic Republic of the Congo
  "IR", # Iran
  "IQ", # Iraq
  "LB", # Lebanon
  "LY", # Libya
  "MM", # Myanmar (Burma)
  "KP", # North Korea
  "RU", # Russia
  "SO", # Somalia
  "SD", # Sudan
  "SY", # Syria
  "UA", # Ukraine
  "VE", # Venezuela
  "YE", # Yemen
  "XX", # Unknown regions: Cloudflare's code when it cannot geolocate the client IP
]

# Must match the zones layer's default_zone_tier
default_zone_tier = "free"

# Lowest plan allowed to carry bot_traffic rules
bot_traffic_min_tier = "pro"

# Lowest plan allowed to carry managed rulesets. Pro is Cloudflare's published
# floor for both the Cloudflare Managed Ruleset and the OWASP Core Ruleset.
# Change it only if your account's entitlement differs.
managed_rules_min_tier = "pro"

# OWASP tuning for Managed Ruleset
waf_owasp_paranoia_level  = 1
waf_owasp_score_threshold = 40

# Deliberately empty. The routes that accept HTML depend on the application, so
# set them in waf.tfvars next to the hostnames that use them.
waf_html_submission_paths = []

# Cloudflare Managed rules skipped by html_submission. Empty until Security
# Events shows one blocking a legitimate submission; rule IDs are global, so an
# ID added here applies everywhere this layer runs.
waf_html_submission_skip_rule_ids = []

# Account-level WAF. Off by default. Turn it on in one folder per account only:
# the account has one entry-point ruleset, and two states owning it overwrite
# each other's rules on alternate applies.
account_waf_enabled = false

# Platform baseline enforced on every Enterprise zone once enabled.
account_waf_baseline_custom_rules = [
  "block_known_exploit_paths",
  "block_disallowed_methods",
  "block_attack_score",
]

# Tuned by the waf_owasp_* settings above. Run waf_managed_rules_action and
# waf_owasp_action as "log" in an account's first deployment if its zones carry
# live traffic that has never been through these rulesets.
account_waf_baseline_managed_rulesets = [
  "cloudflare_managed",
  "owasp_core",
]
