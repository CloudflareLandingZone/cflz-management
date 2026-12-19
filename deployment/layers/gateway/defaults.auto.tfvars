# Layer gateway - platform baseline. Auto-loaded from this directory.

# Precedence below this belongs to the baseline catalogue in locals.gateway.tf,
# so no account rule is evaluated ahead of a platform block.
reserved_precedence_ceiling = 100

# Gateway actions this layer refuses. ["off"] (Do Not Inspect) also refuses the
# baseline bypass_trusted_applications and bypass_trusted_application_types,
# which a Microsoft 365 deployment needs.
restricted_actions = []

# Storing the matched content of a DLP hit - the sensitive data itself - in
# Cloudflare's logs.
allow_dlp_payload_logging = false

allow_disabling_dnssec_validation = false

# Serving a site whose certificate did not validate, with no warning and no log
# entry.
allow_untrusted_certificate_pass_through = false

# Applied to every HTTP allow policy that sets nothing of its own, so a change
# made in the dashboard shows up as drift. One of pass_through, block, error.
default_untrusted_cert_action = "error"

# Cloudflare security category names for the baseline threat rules. Names, not
# IDs - the layer resolves them against the account at plan time, and an
# unrecognised one fails the plan listing what Cloudflare actually offers.
gateway_security_categories = [
  "Command and Control & Botnet",
  "Malware",
]

# Content categories are an acceptable-use decision. Set per account.
gateway_blocked_content_categories = []

# Applications exempted from TLS inspection, and so from DLP, by the baseline
# bypass rule. Set per account.
gateway_bypass_applications = []

# Application types exempted from TLS inspection by the baseline type bypass
# rule. Set per account.
gateway_bypass_application_types = []

# Which DLP profiles the baseline DLP rule blocks on is per account: keys into
# the account's gateway_dlp_profiles, or UUIDs of predefined and dashboard-built
# profiles. Neither can have a platform default.
gateway_dlp_profile_keys = []
gateway_dlp_profile_ids  = []

# File extensions the baseline quarantine rule detonates in Cloudflare's sandbox
# before delivering. Short on purpose - quarantine makes the user wait.
gateway_quarantine_file_types = []

# What a blocked user is told, and where to ask about it.
default_block_notification = {
  enabled = true
  msg     = "This request was blocked by your organisation's internet policy."
}

# An HTTP policy with TLS inspection off is consulted for plaintext HTTP only,
# while the dashboard still lists it as active.
allow_uninspected_http_policies = false

# Blocking every file that could not be scanned - including files past the
# scanner's size limit - turns an antivirus fault into a download outage.
allow_antivirus_fail_closed = false

# Account-level Gateway configuration. Set it in accounts/<account>/gateway.tfvars;
# null leaves the Zero Trust dashboard authoritative.
gateway_settings = null
