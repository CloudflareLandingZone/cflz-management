# Account: account_b, environment: prod - zones.
#
# Identity only: logical key => domain name. Passed to every layer in this
# environment that declares `zones`; those layers refer to a zone by its key.
# Keys are permanent: renaming one destroys and recreates the zone.
#
# Zone settings go in zone_config.tfvars and DNS records in dns.tfvars.

zones = {
  primary = {
    domain_name = "example.net"
  }
}
