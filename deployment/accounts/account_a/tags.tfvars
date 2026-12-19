# Account: account_a - Cloudflare resource tags for the platform scope. Consumed
# here by the zerotrust layer, which tags the Access applications it owns.
#
# Each environment folder has a tags.tfvars of its own for the zones, buckets,
# Workers and databases it deploys - see prod/tags.tfvars. Nothing here is
# inherited by an environment.
#
# Precedence, later wins:
#   defaults -> <type>.defaults -> <type>.resources[<key>] -> pipeline keys
#
# - Resource keys are the logical keys from zerotrust.tfvars - not names, not IDs.
# - A null value drops a key an earlier level set.
# - `managed-by` and `layer` are set by the pipeline on every resource and
#   cannot be set here.
# - Cloudflare replaces a resource's whole tag set on every write, so a tag
#   added in the dashboard to a resource listed here is removed on the next apply.

resource_tags = {
  # Every resource of every type, unless a later level overrides it.
  defaults = { team = "platform" }

  # A value outside its list fails the plan, so "prod" and "production" cannot
  # split one filter into two.
  allowed_values = {
    environment = ["dev", "test", "prod"]
    team        = ["platform", "web", "security"]
  }

  # ---------------------------------------------------------------------------
  # Access applications. No type default - dev, stage and prod applications
  # tend to sit side by side, so each states its own environment.
  # ---------------------------------------------------------------------------
  access_applications = {
    resources = {
      grafana = { environment = "prod" }
    }
  }
}
