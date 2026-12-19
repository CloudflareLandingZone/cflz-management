resource "terraform_data" "preflight" {
  input = {
    gateway_policies    = length(var.gateway_policies)
    baseline_policies   = length(var.gateway_baseline_policies)
    security_categories = length(var.gateway_security_categories)
    content_categories  = length(var.gateway_blocked_content_categories)
    bypass_applications = length(var.gateway_bypass_applications)
    bypass_app_types    = length(var.gateway_bypass_application_types)
    dlp_profiles        = length(var.gateway_dlp_profile_ids) + length(var.gateway_dlp_profile_keys)
    managed_lists       = length(var.gateway_lists)
    managed_dlp         = length(var.gateway_dlp_profiles)
    dns_locations       = length(var.gateway_dns_locations)
    tls_decrypt         = var.gateway_settings == null ? "unmanaged" : tostring(try(var.gateway_settings.tls_decrypt.enabled, "unset"))
    inspection_cert     = var.gateway_inspection_certificate == null ? "unmanaged" : "managed"
  }

  lifecycle {
    # A name Cloudflare does not know resolves to nothing, the selector drops out
    # of the compiled expression, and the rule that is left is broader or
    # narrower than the one somebody wrote. The full list is printed because it
    # is the only place an operator can see it.
    precondition {
      condition     = length(local.unknown_category_names) == 0
      error_message = "A Gateway category name matches nothing in this account's category catalogue: ${join("; ", local.unknown_category_names)}. Valid names: ${join(", ", local.category_names)}."
    }

    # The application catalogue runs to hundreds of entries, so it is counted
    # rather than printed.
    precondition {
      condition     = length(local.unknown_application_names) == 0
      error_message = "A Gateway application name matches nothing in this account's application catalogue: ${join("; ", local.unknown_application_names)}. Use a name from the Application selector in the Zero Trust dashboard; all ${local.application_name_count} are in data.cloudflare_zero_trust_gateway_app_types_list.this.result via `terraform console` on this layer. These names differ from the Access SaaS application list. Application types such as \"Do Not Inspect\" go in application_types or gateway_bypass_application_types. Catalogue entries sharing a word with what you wrote (up to 40): ${join(", ", local.application_name_suggestions)}."
    }

    # The type catalogue is a few dozen entries, so unlike the application
    # catalogue it is printed in full.
    precondition {
      condition     = length(local.unknown_application_type_names) == 0
      error_message = "A Gateway application type name matches nothing in this account's catalogue: ${join("; ", local.unknown_application_type_names)}. Valid types: ${join(", ", local.application_type_names)}. An application (for example \"Microsoft Teams\") goes in applications or gateway_bypass_applications instead."
    }

    precondition {
      condition     = length(local.unsatisfied_baselines) == 0
      error_message = "A selected baseline policy has nothing to act on: ${join("; ", local.unsatisfied_baselines)}. Populate the variable or remove the baseline from gateway_baseline_policies."
    }

    # An unknown key is dropped from the compiled expression rather than failing
    # it, which leaves a rule broader or narrower than the one written - or, for
    # the last key a selector had, a rule with that selector gone entirely.
    precondition {
      condition     = length(local.unknown_list_keys) == 0
      error_message = "A policy names a list key that gateway_lists does not define: ${join("; ", local.unknown_list_keys)}. Defined keys: ${join(", ", sort(keys(var.gateway_lists)))}."
    }

    # Cloudflare accepts a list of the wrong type in any selector and the rule
    # then matches nothing - an IP list read as hostnames contains no hostnames.
    precondition {
      condition     = length(local.mismatched_list_types) == 0
      error_message = "A policy reads a list through a selector that cannot use its type: ${join("; ", local.mismatched_list_types)}. Domain, host and SNI selectors take DOMAIN lists; destination and source IP selectors take IP lists; url_list_keys takes URL lists; identity.user_email_list_keys takes EMAIL lists. Cloudflare would accept the rule and it would never match."
    }

    precondition {
      condition     = length(local.unknown_dlp_profile_keys) == 0
      error_message = "A DLP profile key is not defined in gateway_dlp_profiles: ${join("; ", local.unknown_dlp_profile_keys)}. Defined keys: ${join(", ", sort(keys(var.gateway_dlp_profiles)))}. A predefined or dashboard-built profile is named by UUID in dlp_profile_ids or gateway_dlp_profile_ids instead."
    }

    precondition {
      condition     = length(local.unknown_dns_location_keys) == 0
      error_message = "A policy names a DNS location key that gateway_dns_locations does not define: ${join("; ", local.unknown_dns_location_keys)}. Defined keys: ${join(", ", sort(keys(var.gateway_dns_locations)))}."
    }

    precondition {
      condition     = length(local.default_dns_locations) <= 1
      error_message = "More than one DNS location sets client_default: ${join(", ", local.default_dns_locations)}. An account has one default location; set it on only one."
    }

    precondition {
      condition     = length(local.reserved_precedence_violations) == 0
      error_message = "These policies claim a precedence reserved for the platform baseline: ${join("; ", local.reserved_precedence_violations)}. Precedence below ${var.reserved_precedence_ceiling} belongs to layers/gateway/locals.gateway.tf; a rule placed ahead of the baseline overrides it. Use ${var.reserved_precedence_ceiling} or higher."
    }

    precondition {
      condition     = length(local.restricted_actions_used) == 0 && length(local.restricted_baseline_actions_used) == 0
      error_message = "A restricted Gateway action was requested - account tree: ${join("; ", local.restricted_actions_used)}; baseline: ${join("; ", local.restricted_baseline_actions_used)}. Restricted actions are ${join(", ", var.restricted_actions)}, set in layers/gateway/defaults.auto.tfvars. To allow one, remove it from that list."
    }

    precondition {
      condition     = var.allow_dlp_payload_logging || length(local.dlp_payload_logging_used) == 0
      error_message = "These policies turn on DLP payload logging: ${join(", ", local.dlp_payload_logging_used)}. That writes the matched sensitive data to Cloudflare's logs, readable by anyone with Gateway log access. Set allow_dlp_payload_logging = true for the duration of an investigation, and turn it off afterwards."
    }

    precondition {
      condition     = var.allow_disabling_dnssec_validation || length(local.dnssec_validation_disabled) == 0
      error_message = "These policies disable DNSSEC validation: ${join(", ", local.dnssec_validation_disabled)}. That makes their resolution spoofable. If the cause is a badly signed internal zone, fix the zone; otherwise set allow_disabling_dnssec_validation = true."
    }

    precondition {
      condition     = var.allow_uninspected_http_policies || length(local.uninspected_http_policies) == 0
      error_message = "These HTTP policies are defined while TLS decryption is ${local.tls_decrypt_state == "unmanaged" ? "not managed by Terraform" : "off"}: ${join("; ", local.uninspected_http_policies)}. Gateway applies HTTP policies only to decrypted requests, so these enforce nothing on HTTPS while the dashboard shows them as active. Set gateway_settings.tls_decrypt.enabled = true in accounts/<account>/gateway.tfvars once devices on WARP trust the Gateway CA, or remove the HTTP rules (baseline ones from gateway_baseline_policies). Set allow_uninspected_http_policies = true only if the rules are deliberately plaintext-only or inspection is turned on in a later change."
    }

    precondition {
      condition     = var.allow_untrusted_certificate_pass_through || length(local.untrusted_cert_pass_through_used) == 0
      error_message = "An untrusted certificate is set to pass through: ${join(", ", local.untrusted_cert_pass_through_used)}. The user sees no warning and nothing is logged, so an expired certificate and a machine-in-the-middle look the same. Use \"error\" or \"block\", or set allow_untrusted_certificate_pass_through = true to accept the risk."
    }
  }
}
