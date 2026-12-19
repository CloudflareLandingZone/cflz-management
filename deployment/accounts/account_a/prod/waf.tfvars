# Account: account_a, environment: prod - WAF policies. Consumed by the waf layer only.
#
#   terraform -chdir=layers/waf plan \
#     -var-file=../../accounts/account_a/account.tfvars \
#     -var-file=../../accounts/account_a/prod/zones.tfvars \
#     -var-file=../../accounts/account_a/prod/waf.tfvars
#
# Baseline rules are chosen by name from the catalogue in layers/waf/locals.waf.tf. Only genuinely bespoke logic needs a raw expression.

# Corporate egress ranges, overriding the empty default in
# layers/waf/defaults.auto.tfvars. The baseline admin rules below depend on
# them: anything not listed here is treated as untrusted.
waf_trusted_ip_ranges = [
  "203.0.113.0/24",
  "198.51.100.7",
]

waf_blocked_countries = ["BY", "CU", "IR", "KP", "RU", "SY"]

# Routes that accept HTML by design, needed by the html_submission exception
# below. Regular expressions, each anchored to one route shape.
# waf_html_submission_paths = [
#   "/templates/new",
#   "/templates/[0-9]+",
# ]

# Account-level WAF: only for an account with the account-level WAF entitlement.
# Enforces the platform baseline (layers/waf/defaults.auto.tfvars) on Enterprise
# zones centrally. Re-issue the terraform-waf-apply token with ACCOUNT_WAF=1
# before enabling. Left off here: this account's zones are not Enterprise.
# The account entry points exist once per account, so enable it in one folder
# only - here to list prod's zones in zone_keys, or the account folder's
# waf.tfvars with zone_keys left empty. Never in test/ as well.
# account_waf_enabled = true
#
# account_waf = {
#   zone_keys = [] # empty = every Enterprise zone in the account
#   custom_rules = [
#     {
#       name       = "Block legacy XML-RPC endpoint on every zone"
#       expression = "http.request.uri.path eq \"/xmlrpc.php\""
#     },
#   ]
# }

waf_policies = {
  primary = {
    zone_key = "primary"
    bot_traffic = {
      search   = "allow"             # indexes content to answer questions about it later
      agent    = "managed_challenge" # acting in real time on a person's behalf
      training = "block"             # crawling to train or fine-tune a model
    }

    # Only on an Enterprise zone with the Bot Management add-on confirmed. Any
    # rule reading cf.bot_management.*, such as the challenge_undisclosed_bots
    # baseline, fails the plan without it. This zone is business, so left off.
    # bot_management_enabled = true

    baseline_custom_rules = [
      "block_admin_from_untrusted",
      "block_known_exploit_paths",
      "log_trusted_admin_access",
    ]

    baseline_rate_limits = [
      "auth_brute_force",
      "api_general",
    ]

    # Cloudflare Managed Rulesets
    baseline_managed_rulesets = [
      "cloudflare_managed",
      "owasp_core",
    ]

    # WAF exceptions - only when a managed rule blocks legitimate traffic.
    # Scope to hostnames behind Cloudflare Access: the exception switches the
    # HTML injection checks off for those routes on these hosts.
    # baseline_managed_exceptions = {
    #   html_submission = {
    #     hostnames = ["app.example.com"]
    #   }
    # }

    # Appended after the baseline rules, so it evaluates later.
    custom_block_rules = [
      {
        name        = "Block legacy XML-RPC endpoint"
        expression  = "http.request.uri.path eq \"/xmlrpc.php\""
        action      = "block"
        description = "Unused by this application and heavily probed."
      },
    ]
  }

  # No entry for "mail": that zone proxies nothing, so there is no edge traffic to
  # filter. The waf layer will not look it up or create any ruleset for it.
}
