# Account: account_a, environment: prod - zones.
#
# Identity only: logical key => domain name. Passed to every layer in this environment that declares `zones`. So you only need to reference "primary" instead of your domain.
# Keys are permanent. Renaming one destroys and recreates the zone in the zones. Don't change unless you fancy remaking it fully.
# Keys are local to this folder: "primary" here and "primary" in ../dev are different zones, in different states.
#
# Zone settings live in zone_config.tfvars and DNS records in dns.tfvars, not here - the waf and load_balancing layers do not require seeing either.

zones = {
  primary = {
    domain_name = "example.com"
    zone_tier   = "business"
  }

  mail = {
    domain_name = "example.org"
    # No zone_tier, so this zone falls back to default_zone_tier ("free").
  }
}
