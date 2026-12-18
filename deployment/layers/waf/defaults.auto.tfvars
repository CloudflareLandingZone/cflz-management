# Layer waf - platform baseline. Auto-loaded from this directory.
#
# Global policy, customer-agnostic. Per-account values (real corporate egress
# ranges, regulatory geoblocks) belong in accounts/<account>/waf.tfvars, which is
# passed later and therefore wins.
#
# Committed: contains no account IDs, tokens or customer names.

# Paths the block_admin_from_untrusted and log_trusted_admin_access baseline rules
# treat as administrative. Matched with `contains`, so "/admin" also covers
# "/admin/config".

# NOTE: Add your own admin paths here
waf_admin_paths = [
  # Generic
  "/admin",
  "/administrator",
  "/phpmyadmin",

  # WordPress
  "/wp-login.php",
  "/wp-admin",

  # Typical Login Points - Recommend to adjust if needed / note this will autoblock login paths if not on trusted IPs (Not useful if being deployed to public website)
  "/user/login",
  "/user/password",
  "/user/register",
]

# Deliberately empty. Populate per account with the real corporate egress ranges; not here.
waf_trusted_ip_ranges = []

# Platform geoblock list for the geoblock_countries baseline rule. It blocks
# nothing on its own: a policy must select that rule. An account that sets its
# own waf_blocked_countries replaces this list outright rather than merging.
#
# A dynamic control, not a fixed list. Review it regularly against concentrated
# cybercriminal activity, current geopolitical tensions and active conflicts,
# and data from global threat intelligence partners.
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
# Raise it only if your account's entitlement genuinely differs.
managed_rules_min_tier = "pro"

# OWASP tuning for Managed Ruleset
waf_owasp_paranoia_level  = 1
waf_owasp_score_threshold = 40

# Deliberately empty. The routes that accept HTML depend on the application, so
# set them per account next to the hostnames that use them.
waf_html_submission_paths = []

# Cloudflare Managed rules skipped by html_submission. Empty until Security
# Events shows one blocking a legitimate submission; rule IDs are global, so an
# ID added here applies to every account.
waf_html_submission_skip_rule_ids = []

# Account-level WAF. Off by default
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
