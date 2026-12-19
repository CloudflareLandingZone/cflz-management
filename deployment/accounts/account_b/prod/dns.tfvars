# Account: account_b, environment: prod - DNS configuration. Consumed by the dns layer only.
#
#   terraform -chdir=layers/dns plan \
#     -var-file=../../accounts/account_b/account.tfvars \
#     -var-file=../../accounts/account_b/prod/zones.tfvars \
#     -var-file=../../accounts/account_b/prod/dns.tfvars
#
# Keys must match zones.tfvars. A key with no matching zone fails the plan rather than silently deploying a zone with no records
#
# Zone settings (TLS posture, security level and the rest) are in zone_config.tfvars.
#
# Reminder: proxied = true needs ttl = 1 and only works on A/AAAA/CNAME. Names may
# be "@", relative, or fully-qualified - the module qualifies them either way, so
# "www" and "www.example.com" are the same record and declaring both fails.

dns_config = {
  primary = {
    dns_records = [
      { name = "@", type = "A", content = "203.0.113.20", ttl = 1, proxied = true },
      { name = "shop", type = "CNAME", content = "example.net", ttl = 1, proxied = true },
    ]
  }
}
