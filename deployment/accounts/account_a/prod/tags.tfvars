# Account: account_a, environment: prod - Cloudflare resource tags. Consumed by
# the zones, r2, workers and d1 layers in this environment, each of which tags
# only the resources it owns, from its own section below.
#
# Precedence, later wins:
#   defaults -> <type>.defaults -> <type>.resources[<key>] -> pipeline keys
#
# - Resource keys are the logical keys from this folder's zones.tfvars,
#   r2.tfvars, workers.tfvars and d1.tfvars - not names, not IDs.
# - A null value drops a key an earlier level set.
# - `managed-by` and `layer` are set by the pipeline on every resource and
#   cannot be set here.
# - Cloudflare replaces a resource's whole tag set on every write, so a tag
#   added in the dashboard to a resource listed here is removed on the next apply.

resource_tags = {
  # Everything this folder deploys is prod, unless a later level overrides it.
  defaults = { environment = "prod", team = "platform" }

  # A value outside its list fails the plan, so "prod" and "production" cannot
  # split one filter into two.
  allowed_values = {
    environment = ["dev", "test", "prod"]
    team        = ["platform", "web", "security"]
  }

  # ---------------------------------------------------------------------------
  # Zones
  # ---------------------------------------------------------------------------
  zones = {
    resources = {
      primary = { team = "web" }
    }
  }

  # ---------------------------------------------------------------------------
  # R2 buckets
  # ---------------------------------------------------------------------------
  r2_buckets = {
    resources = {
      public_assets = { team = "web" }
      log_archive   = { team = "security" }
    }
  }

  # ---------------------------------------------------------------------------
  # KV namespaces
  # ---------------------------------------------------------------------------
  kv_namespaces = {
    resources = {
      # Read by tooling outside this environment too, so the folder-wide
      # default is dropped rather than tagging it as prod's alone.
      cache = { environment = null }
    }
  }

  # ---------------------------------------------------------------------------
  # D1 databases
  # ---------------------------------------------------------------------------
  d1_databases = {
    resources = {
      telemetry = { team = "platform" }
    }
  }

  # ---------------------------------------------------------------------------
  # Queues
  # ---------------------------------------------------------------------------
  queues = {
    resources = {
      telemetry     = { team = "platform" }
      telemetry_dlq = { team = "platform" }
    }
  }

  # ---------------------------------------------------------------------------
  # Workers
  # ---------------------------------------------------------------------------
  worker_scripts = {
    resources = {
      security_headers    = { team = "web" }
      telemetry_processor = { team = "platform" }
    }
  }
}
