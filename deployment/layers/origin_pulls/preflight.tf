# Cross-variable checks

resource "terraform_data" "preflight" {
  input = {
    zones                 = length(var.zones)
    configured_zones      = length(local.managed_zones)
    zone_level_enabled    = length([for enabled in local.zone_level_enabled : enabled if enabled])
    hostname_associations = sum(concat([0], [for config in local.managed_zones : length(config.hostnames)]))
  }

  lifecycle {
    precondition {
      condition     = length(local.orphaned_origin_pull_keys) == 0
      error_message = "origin_pulls has entries with no matching zone in var.zones: ${join(", ", local.orphaned_origin_pull_keys)}. Valid zone keys: ${join(", ", keys(var.zones))}."
    }

    precondition {
      condition     = length(local.missing_certificates) == 0
      error_message = "These entries name a certificate that was not supplied: ${join("; ", local.missing_certificates)}. Supplied keys: ${join(", ", local.supplied_certificate_keys)}. Supply them as TF_VAR_origin_pull_certificates in the folder's plan environment (<account>-plan or <account>-<env>-plan), keyed by the same key, not in a .tfvars file. Use certificate_id instead for one already uploaded to the zone outside Terraform."
    }

    # An unreferenced certificate's private key still lands in this layer's state.
    precondition {
      condition     = length(local.orphaned_certificates) == 0
      error_message = "origin_pull_certificates holds certificates nothing refers to: ${join(", ", local.orphaned_certificates)}. Either an entry was removed and its certificate was not, or a certificate_key is misspelled. Remove it from the environment secret, and revoke it if it was ever deployed."
    }

    precondition {
      condition     = var.allow_shared_cloudflare_certificate || length(local.shared_certificate_zones) == 0
      error_message = "allow_shared_cloudflare_certificate is false, and these zones would run Authenticated Origin Pulls on the certificate Cloudflare presents by default: ${join("; ", local.shared_certificate_zones)}. That certificate is shared by every Cloudflare customer, so it identifies Cloudflare, not this account. Give each zone a certificate of its own through certificate_key, or set allow_shared_cloudflare_certificate = true in layers/origin_pulls/defaults.auto.tfvars."
    }
  }
}

# A `check`, not a precondition: Cloudflare's default certificate is a valid
# choice, so this warns without failing the plan. Default and dedicated
# certificates look the same in the diff (`enabled = true`).
check "shared_certificate_identifies_cloudflare_not_you" {
  assert {
    condition     = length(local.shared_certificate_zones) == 0
    error_message = "${length(local.shared_certificate_zones)} zone(s) run Authenticated Origin Pulls on the certificate Cloudflare presents by default: ${join("; ", local.shared_certificate_zones)}. An origin that trusts it accepts requests proxied through any Cloudflare account, not only this one. Where the origin must identify this account, upload a certificate of your own and set certificate_key."
  }
}
