# Account: account_a, environment: prod - zones.
#
# Identity only: logical key => domain name. Passed to every layer in this
# environment that declares `zones`; those layers refer to a zone by its key.
# Keys are permanent: renaming one destroys and recreates the zone.
# Keys are local to this folder: "primary" here and "primary" in ../dev are different zones, in different states.
#
# Zone settings go in zone_config.tfvars and DNS records in dns.tfvars.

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
