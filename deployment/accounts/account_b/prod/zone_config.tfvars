# Account: account_b, environment: prod - zone configuration. Consumed by the zones layer only.
#
#   terraform -chdir=layers/zones plan \
#     -var-file=../../accounts/account_b/account.tfvars \
#     -var-file=../../accounts/account_b/prod/zones.tfvars \
#     -var-file=../../accounts/account_b/prod/zone_config.tfvars
#
# Keys must match zones.tfvars. DNS records do not go here: they belong in
# dns.tfvars, which the dns layer owns.
#
# What belongs here, per zone:
#   zone_type            full | partial | secondary | internal
#   paused               true stops Cloudflare proxying the whole zone
#   ssl_mode             off | flexible | full | strict
#   min_tls_version      1.0 | 1.1 | 1.2 | 1.3
#   tls_1_3              on | off | zrt  (zrt adds 0-RTT; only for idempotent origins)
#   always_use_https     on | off
#   dnssec               true signs the zone (full or secondary only)
#   zone_settings        extra setting_id => value pairs, merged over the defaults
#   manage_subscription  BILLING - lets Terraform move this zone's rate plan
#   bot_management       replaces the account-wide default wholesale

zone_config = {
  primary = {
    # Example of tuning Security Level of how CF Evaluates Threat Scores / Challenges for inbound traffic.
    zone_settings = {
      security_level = "high"
    }
  }
}
