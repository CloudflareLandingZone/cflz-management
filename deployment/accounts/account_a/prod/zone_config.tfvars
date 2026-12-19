# Account: account_a, environment: prod - zone configuration. Consumed by the zones layer only.
#
#   terraform -chdir=layers/zones plan \
#     -var-file=../../accounts/account_a/account.tfvars \
#     -var-file=../../accounts/account_a/prod/zones.tfvars \
#     -var-file=../../accounts/account_a/prod/zone_config.tfvars
#
# Keys must match zones.tfvars
#
# What belongs here, per zone:
#   zone_type            full | partial | secondary | internal
#   paused               true stops Cloudflare proxying the whole zone
#   ssl_mode             off | flexible | full | strict
#   min_tls_version      1.0 | 1.1 | 1.2 | 1.3
#   tls_1_3              on | off | zrt  (zrt adds 0-RTT; only for idempotent origins)
#   always_use_https     on | off
#   dnssec               true signs the zone (full or secondary only); publish the
#                        DS record from the zones layer's `dnssec` output at the
#                        registrar. Remove that DS record BEFORE setting it back to false.
#   zone_settings        extra setting_id => value pairs, merged over the defaults
#   manage_subscription  BILLING - lets Terraform move this zone's rate plan
#   bot_management       replaces the account-wide default wholesale

zone_config = {
  primary = {
    # Example of how to override the defaults applied by layers/zones/defaults.auto.tfvars
    ssl_mode         = "full"
    min_tls_version  = "1.2"
    always_use_https = "on"

    # Any other zone setting goes in zone_settings. A key placed directly on the
    # zone is not part of zone_config's type, so Terraform drops it without error.
    zone_settings = {
      security_level = "medium"
    }

    # Sign this zone. After apply, publish the DS record from the zones layer's
    # `dnssec` output at the registrar.
    dnssec = true
  }
}
