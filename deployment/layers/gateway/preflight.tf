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
      error_message = "A Gateway application name matches nothing in this account's application catalogue: ${join("; ", local.unknown_application_names)}. Cloudflare publishes ${local.application_name_count} applications for this account (application types such as \"Do Not Inspect\" go in application_types or gateway_bypass_application_types); the names are the ones shown by the Application selector in the Zero Trust dashboard, and the full list can be read with `terraform console` on this layer as data.cloudflare_zero_trust_gateway_app_types_list.this.result. Catalogue entries sharing a word with what you wrote (up to 40): ${join(", ", local.application_name_suggestions)}. Note the Gateway application catalogue is not the SaaS application list in Access - the same product appears in both under different names."
    }

    # The type catalogue is a few dozen entries, so unlike the application
    # catalogue it is printed in full.
    precondition {
      condition     = length(local.unknown_application_type_names) == 0
      error_message = "A Gateway application type name matches nothing in this account's catalogue: ${join("; ", local.unknown_application_type_names)}. Valid types: ${join(", ", local.application_type_names)}. An application (for example \"Microsoft Teams\") goes in applications or gateway_bypass_applications instead."
    }

    precondition {
      condition     = length(local.unsatisfied_baselines) == 0
      error_message = "A selected baseline policy has nothing to act on: ${join("; ", local.unsatisfied_baselines)}. An empty selector set renders as `in {}`, which Cloudflare rejects as a syntax error, and a rule that matched nothing would sit in the dashboard looking like a control. Populate the variable or remove the baseline from gateway_baseline_policies."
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
      error_message = "More than one DNS location sets client_default: ${join(", ", local.default_dns_locations)}. An account has exactly one default location; each apply would hand the flag to whichever Cloudflare wrote last, and the plan after it would show the others drifting. Set it on one."
    }

    precondition {
      condition     = length(local.reserved_precedence_violations) == 0
      error_message = "These policies claim a precedence reserved for the platform baseline: ${join("; ", local.reserved_precedence_violations)}. Precedence below ${var.reserved_precedence_ceiling} belongs to layers/gateway/locals.gateway.tf. Gateway evaluates a builder in ascending precedence and stops at the first allow or block that matches, so a rule in front of the baseline is the baseline switched off for whatever it matches."
    }

    precondition {
      condition     = length(local.restricted_actions_used) == 0 && length(local.restricted_baseline_actions_used) == 0
      error_message = "A restricted Gateway action was requested - account tree: ${join("; ", local.restricted_actions_used)}; baseline: ${join("; ", local.restricted_baseline_actions_used)}. Restricted actions are ${join(", ", var.restricted_actions)}, set in layers/gateway/defaults.auto.tfvars. Allowing one means removing it from that list on a pull request that says why."
    }

    # Payload logging writes the matched content - the card number, the
    # identifier, the key - into Gateway's logs, where anybody with log access can
    # read it. Useful while tuning a profile, and not something to leave on.
    precondition {
      condition     = var.allow_dlp_payload_logging || length(local.dlp_payload_logging_used) == 0
      error_message = "These policies turn on DLP payload logging: ${join(", ", local.dlp_payload_logging_used)}. That stores the fragment of the request that triggered the match - which is the sensitive data the policy exists to protect - in Cloudflare's logs, readable by everybody with Gateway log access and retained on Cloudflare's terms. Set allow_dlp_payload_logging = true on a pull request naming the investigation it is for, and turn it off again afterwards."
    }

    precondition {
      condition     = var.allow_disabling_dnssec_validation || length(local.dnssec_validation_disabled) == 0
      error_message = "These policies disable DNSSEC validation: ${join(", ", local.dnssec_validation_disabled)}. DNSSEC is what stops a forged answer being accepted for a signed zone, and turning it off makes that policy's resolution spoofable. The usual cause is an internal zone that is signed badly, which is a problem to fix at the zone. Set allow_disabling_dnssec_validation = true if it is genuinely the answer."
    }

    # The quietest failure Gateway has: the rules exist, the dashboard shows
    # them enforced, and an HTTPS request never reaches them.
    precondition {
      condition     = var.allow_uninspected_http_policies || length(local.uninspected_http_policies) == 0
      error_message = "These HTTP policies are defined while TLS decryption is ${local.tls_decrypt_state == "unmanaged" ? "not managed by Terraform" : "off"}: ${join("; ", local.uninspected_http_policies)}. Gateway only applies an HTTP policy to a request it decrypted, so on an HTTPS estate these enforce nothing while the Zero Trust dashboard lists them as active - no block page, no log entry, no sign anything is wrong. Set gateway_settings.tls_decrypt.enabled = true in accounts/<account>/gateway.tfvars, having first confirmed the devices on WARP trust the CA Gateway presents, or drop the HTTP rules (a baseline one from gateway_baseline_policies) until it is. Set allow_uninspected_http_policies = true only if the rules are deliberately plaintext-only or inspection is being turned on in a later change."
    }

    precondition {
      condition     = var.allow_untrusted_certificate_pass_through || length(local.untrusted_cert_pass_through_used) == 0
      error_message = "An untrusted certificate is set to pass through: ${join(", ", local.untrusted_cert_pass_through_used)}. The user sees no warning and the log records no failure, so an expired internal certificate and a machine-in-the-middle look identical and neither is reported. \"error\" and \"block\" both leave a trail. Set allow_untrusted_certificate_pass_through = true if the risk is understood and accepted."
    }
  }
}
