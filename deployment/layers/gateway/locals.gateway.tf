# Platform Gateway baseline catalogue.
#
# The Secure Web Gateway rules a deployment is likely to want on every account.
#
# Every entry carries the same attribute set, including the ones it does not use,
# because Terraform needs one type across the map.
#
# PRECEDENCE: unique across every entry here, DNS and HTTP alike. Cloudflare
# keeps all three builders in one rule collection, so a number reused between a
# DNS and an HTTP policy is rejected at apply with 409 "A rule with this
# precedence already exists" - and because Terraform creates them concurrently,
# whichever loses the race is arbitrary. Ordering within a type is what the
# relative values express; the gaps between them are deliberate headroom.

locals {
  gateway_baseline_catalogue = {
    # Cheapest enforcement point there is: the answer is refused before a
    # connection exists, so nothing is dialled and nothing is decrypted.
    block_security_threats = {
      name        = "Baseline - block security threats (DNS)"
      type        = "dns"
      action      = "block"
      precedence  = 10
      description = "Baseline - block Cloudflare security categories at DNS"

      security_categories = var.gateway_security_categories
      content_categories  = []
      applications        = []
      application_types   = []
      dlp_profile_ids     = []
      download_file_types = []

      block_reason          = "This site is categorised as a security threat."
      block_page_enabled    = true
      quarantine_file_types = null
    }

    # The same categories again at L7, and not redundant. A DNS policy only sees
    # the queries that come to Gateway's resolver, and a browser resolving over
    # DNS-over-HTTPS to somebody else's resolver never sends one. The HTTP policy
    # sees the connection either way.
    block_security_threats_http = {
      name        = "Baseline - block security threats (HTTP)"
      type        = "http"
      action      = "block"
      precedence  = 30
      description = "Baseline - block Cloudflare security categories at HTTP, for clients that do not use Gateway's resolver"

      security_categories = var.gateway_security_categories
      content_categories  = []
      applications        = []
      application_types   = []
      dlp_profile_ids     = []
      download_file_types = []

      block_reason          = "This site is categorised as a security threat."
      block_page_enabled    = null
      quarantine_file_types = null
    }

    block_disallowed_content = {
      name        = "Baseline - block disallowed content categories"
      type        = "dns"
      action      = "block"
      precedence  = 40
      description = "Baseline - block the content categories this account does not permit"

      security_categories = []
      content_categories  = var.gateway_blocked_content_categories
      applications        = []
      application_types   = []
      dlp_profile_ids     = []
      download_file_types = []

      block_reason          = "This site is in a category the organisation does not permit."
      block_page_enabled    = true
      quarantine_file_types = null
    }

    # The content block again at L7, for the same reason the threat block is
    # repeated: a client resolving over somebody else's DNS-over-HTTPS never
    # sends the DNS policy a query to refuse.
    block_disallowed_content_http = {
      name        = "Baseline - block disallowed content categories (HTTP)"
      type        = "http"
      action      = "block"
      precedence  = 45
      description = "Baseline - block the content categories this account does not permit, at HTTP"

      security_categories = []
      content_categories  = var.gateway_blocked_content_categories
      applications        = []
      application_types   = []
      dlp_profile_ids     = []
      download_file_types = []

      block_reason          = "This site is in a category the organisation does not permit."
      block_page_enabled    = null
      quarantine_file_types = null
    }

    # Do Not Inspect by application TYPE. Cloudflare's own "Do Not Inspect" type
    # gathers the hostnames it knows break under decryption (pinned clients,
    # device management, OS update channels), and new members arrive without a
    # pull request - which a list of named applications cannot offer.
    bypass_trusted_application_types = {
      name        = "Baseline - do not inspect trusted application types"
      type        = "http"
      action      = "off"
      precedence  = 15
      description = "Baseline - bypass TLS inspection for application types that cannot tolerate it"

      security_categories = []
      content_categories  = []
      applications        = []
      application_types   = var.gateway_bypass_application_types
      dlp_profile_ids     = []
      download_file_types = []

      block_reason          = null
      block_page_enabled    = null
      quarantine_file_types = null
    }

    # Do Not Inspect policy
    bypass_trusted_applications = {
      name        = "Baseline - do not inspect trusted applications"
      type        = "http"
      action      = "off"
      precedence  = 20
      description = "Baseline - bypass TLS inspection for applications that cannot tolerate it"

      security_categories = []
      content_categories  = []
      applications        = var.gateway_bypass_applications
      application_types   = []
      dlp_profile_ids     = []
      download_file_types = []

      block_reason          = null
      block_page_enabled    = null
      quarantine_file_types = null
    }

    block_dlp_matches = {
      name        = "Baseline - block DLP matches"
      type        = "http"
      action      = "block"
      precedence  = 50
      description = "Baseline - block requests whose body matches a DLP profile"

      security_categories = []
      content_categories  = []
      applications        = []
      application_types   = []
      dlp_profile_ids = concat(
        var.gateway_dlp_profile_ids,
        [for key in var.gateway_dlp_profile_keys : local.dlp_profile_ids_by_key[key] if contains(keys(var.gateway_dlp_profiles), key)],
      )
      download_file_types = []

      block_reason          = "This request contained data the organisation does not permit to be sent to this destination."
      block_page_enabled    = null
      quarantine_file_types = null
    }

    quarantine_risky_downloads = {
      name        = "Baseline - quarantine risky downloads"
      type        = "http"
      action      = "quarantine"
      precedence  = 60
      description = "Baseline - detonate executable downloads in Cloudflare's file sandbox before delivering them"

      security_categories = []
      content_categories  = []
      applications        = []
      application_types   = []
      dlp_profile_ids     = []
      download_file_types = var.gateway_quarantine_file_types

      block_reason          = null
      block_page_enabled    = null
      quarantine_file_types = var.gateway_quarantine_file_types
    }
  }

  # Guards: which baseline needs which variable populated
  gateway_baseline_requirements = {
    block_security_threats = {
      satisfied = length(var.gateway_security_categories) > 0
      reason    = "gateway_security_categories is empty, so this rule would block nothing and `any(dns.security_category[*] in {})` is not a valid Cloudflare expression."
    }
    block_security_threats_http = {
      satisfied = length(var.gateway_security_categories) > 0
      reason    = "gateway_security_categories is empty, so this rule would block nothing."
    }
    block_disallowed_content = {
      satisfied = length(var.gateway_blocked_content_categories) > 0
      reason    = "gateway_blocked_content_categories is empty. Which content categories an account blocks is an acceptable-use decision, so there is no default that could be assumed here."
    }
    block_disallowed_content_http = {
      satisfied = length(var.gateway_blocked_content_categories) > 0
      reason    = "gateway_blocked_content_categories is empty. Which content categories an account blocks is an acceptable-use decision, so there is no default that could be assumed here."
    }
    bypass_trusted_application_types = {
      satisfied = length(var.gateway_bypass_application_types) > 0
      reason    = "gateway_bypass_application_types is empty, so this rule would exempt nothing from inspection while appearing in the dashboard as a bypass."
    }
    bypass_trusted_applications = {
      satisfied = length(var.gateway_bypass_applications) > 0
      reason    = "gateway_bypass_applications is empty, so this rule would exempt nothing from inspection while appearing in the dashboard as a bypass."
    }
    block_dlp_matches = {
      satisfied = length(var.gateway_dlp_profile_ids) + length(var.gateway_dlp_profile_keys) > 0
      reason    = "gateway_dlp_profile_keys and gateway_dlp_profile_ids are both empty. Name a profile from gateway_dlp_profiles by key, or a predefined or dashboard-built profile by UUID; without one there is nothing for this rule to match."
    }
    quarantine_risky_downloads = {
      satisfied = length(var.gateway_quarantine_file_types) > 0
      reason    = "gateway_quarantine_file_types is empty, so this rule would quarantine nothing."
    }
  }
}
