# Account: account_a, environment: test - DNS configuration. Consumed by the dns layer only.
#
#   terraform -chdir=layers/dns plan \
#     -var-file=../../accounts/account_a/account.tfvars \
#     -var-file=../../accounts/account_a/test/zones.tfvars \
#     -var-file=../../accounts/account_a/test/dns.tfvars
#
# Keys must match this folder's zones.tfvars.

dns_config = {
  primary = {
    dns_records = [
      { name = "@", type = "A", content = "198.51.100.20", ttl = 1, proxied = true },
      { name = "www", type = "CNAME", content = "yourorg-test.example", ttl = 1, proxied = true },
    ]
  }
}
