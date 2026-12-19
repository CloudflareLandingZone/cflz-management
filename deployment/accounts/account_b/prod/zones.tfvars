# Account: account_b, environment: prod - zones.
#
# Identity only: logical key => domain name. Passed to every layer in this environment that declares `zones`. So you only need to reference "primary" instead of your domain.
# Keys are permanent. Renaming one destroys and recreates the zone in the zones. Don't change unless you fancy remaking it fully.
#
# Zone settings live in zone_config.tfvars and DNS records in dns.tfvars, not here - the waf and load_balancing layers do not require seeing either.

zones = {
  primary = {
    domain_name = "example.net"
  }
}
