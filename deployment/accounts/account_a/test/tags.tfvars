# Account: account_a, environment: test - Cloudflare resource tags. Consumed by
# the zones layer in this environment. See ../prod/tags.tfvars for the fuller
# worked example.

resource_tags = {
  defaults = { environment = "test", team = "web" }

  allowed_values = {
    environment = ["dev", "test", "prod"]
    team        = ["platform", "web", "security"]
  }
}
