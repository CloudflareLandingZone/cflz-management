# Account: account_b - Cloudflare Gateway (Secure Web Gateway).
#
# A smaller deployment than account_a: the DNS threat baseline and one account
# rule, with no TLS inspection and no DLP profiles yet.
#
# gateway_settings is unmanaged, so block_security_threats_http is not selected:
# without TLS inspection an HTTP policy sees plaintext HTTP alone, and the layer
# refuses the plan. Add it in the change that turns inspection on
# (gateway_inspection_certificate and gateway_settings.tls_decrypt, as account_a
# does), once every device trusts the CA.

gateway_baseline_policies = [
  "block_security_threats",
]

# Nothing is exempted from inspection on this account example.
gateway_bypass_applications = []

gateway_dlp_profile_ids       = []
gateway_quarantine_file_types = []

# The account's own public address space, shared by any policy that needs it.
gateway_lists = {
  corporate_ranges = {
    name        = "Corporate source ranges"
    type        = "IP"
    description = "Every public range the account's sites and VPN egress from"
    items = [
      { value = "198.51.100.0/24", description = "Head office" },
      { value = "192.0.2.0/24", description = "Branch office" },
    ]
  }
}

gateway_blocked_content_categories = []

gateway_policies = {
  # Default-deny: `negate` inverts the whole compiled expression, so this blocks
  # everything not from corporate_ranges.
  block_traffic_from_unknown_ranges = {
    name        = "Block traffic from unknown source ranges"
    type        = "network"
    action      = "block"
    precedence  = 100
    description = "Anything reaching Gateway from outside the account's own address space"

    match = {
      negate              = true
      source_ip_list_keys = ["corporate_ranges"]
    }

    settings = {
      block_reason = "This device is not on a network the organisation recognises."
    }
  }
}
