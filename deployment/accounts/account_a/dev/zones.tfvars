# Account: account_a, environment: dev - zones.
#
# Identity only: logical key => domain name. Passed to every layer in this environment that declares `zones`.
# Keys are permanent, and local to this folder: "primary" here is not prod's "primary". The two are separate zones in separate states.

zones = {
  primary = {
    domain_name = "yourorg-dev.example"
    # No zone_tier, so this zone falls back to default_zone_tier ("free").
  }
}
