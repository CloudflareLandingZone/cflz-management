# Account: account_a - Cloudflare Gateway (Secure Web Gateway).
#
# A baseline meant to be dropped onto a new account and then edited.
#
# Three enforcement pipelines: dns, network and http. Gateway walks each one in
# ascending precedence and stops at the first allow or block it matches.
#
# PRECEDENCE IS UNIQUE ACROSS THE WHOLE ACCOUNT, not per pipeline. Cloudflare
# keeps every Gateway rule in one collection, so a dns and an http policy
# sharing a number is rejected (409 "A rule with this precedence already
# exists"), and the module fails the plan on it first. Each pipeline therefore
# gets its own band of numbers; only the order within a band matters.
#
# Precedence below 100 is reserved for the platform baseline in
# layers/gateway/locals.gateway.tf. The bands used below are:
#
#   dns      1000-1099  resolver-level blocks and location scoping
#            1100-1199  acceptable use
#   network  2000-2999  L4 blocks, each allow immediately above the block it exempts
#   http     3000-3099  inspection decisions and SaaS tenant control
#            3100-3199  content and payload blocks
#            3200-3299  isolation
#            3300+      acceptable use
#
# NAMES ARE RESOLVED AT PLAN TIME. Every category and application below is named
# rather than numbered, and the layer resolves it against this account's own
# Cloudflare catalogue. A name Cloudflare does not publish fails the plan and
# prints the list of valid names, so a rename on Cloudflare's side is a
# failed plan rather than a rule that quietly matches nothing. Expect to correct
# one or two of these on first apply.
#
# EDIT before this is a real baseline:
#   - gateway_dlp_profiles               the patterns this organisation's data takes
#   - gateway_lists                      the threat feed entries
#   - gateway_dns_locations              each site's public egress range
#   - allow_sanctioned_smtp_relay        the relay address
#   - allow_sanctioned_admin_endpoints   the bastion ranges
#   - restrict_microsoft_365_tenants     the tenant (do not enable yet, see the policy)
#   - restrict_google_workspace_tenants  the domain (do not enable yet, see the policy)
#   - allow_sanctioned_software_sources  the download mirrors this estate uses
#   - gateway_inspection_certificate     roll out in two steps, see below

# TLS inspection. Every HTTP policy in this file except the Do Not Inspect one
# matches on something only visible after decryption (files, DLP, uploads,
# isolation), so with inspection off they enforce nothing on HTTPS and the
# layer refuses the plan.
#
# Cloudflare rejects tls_decrypt without an active CA, so the layer generates
# and activates one. On a real account do this in two pull requests: first the
# certificate alone with allow_uninspected_http_policies = true, then, once
# every device on the Cloudflare One Client trusts the new root, turn
# tls_decrypt on and remove the allow. Turning both on together gives every user
# a certificate error on every HTTPS site.
#
# The account's Gateway configuration already exists in Cloudflare. Because
# gateway_settings is set, layers/gateway/imports.tf adopts it on the first
# apply instead of writing it from this block alone; read that plan for fields
# it would clear.
gateway_inspection_certificate = {}

gateway_settings = {
  tls_decrypt = { enabled = true }
}

# Policies already made in the dashboard are not matched by name: a policy here
# with the same name becomes a second copy. To adopt one instead, map its name
# to its existing rule ID (the query is in layers/gateway/imports.tf). Remove
# the entry after the apply that adopts it.
#
# gateway_policy_import_ids = {
#   "Block third-party DNS resolvers" = "00000000-0000-0000-0000-000000000000"
# }

# Platform baseline

gateway_baseline_policies = [
  "block_security_threats",
  "block_security_threats_http",
  "block_dlp_matches",
  "quarantine_risky_downloads",
]

# The core threat set, blocked at DNS and again at HTTP by the two baseline
# threat rules. Overrides the platform default in layers/gateway/defaults.auto.tfvars.
gateway_security_categories = [
  "Command and Control & Botnet",
  "Malware",
  "Phishing",
  "Cryptomining",
  "Spyware",
  "Spam",
  "DGA Domains",
  "DNS Tunneling",
  "Anonymizer",
]

# Nothing is exempted from inspection by the baseline
# The account-level pair at HTTP 3000/3010 does it instead.
gateway_bypass_applications = []

# Whole application types can be bypassed too (baseline
# bypass_trusted_application_types). Cloudflare's "Do Not Inspect" type is the
# usual candidate, but it holds well over a hundred applications - consumer
# storage and AI chat among them - so read its membership before selecting it.
# gateway_bypass_application_types = ["Do Not Inspect"]

# The baseline DLP rule blocks on the profiles named here by key, from
# gateway_dlp_profiles below. Cloudflare's predefined profiles (Financial
# Information, Credentials and Secrets, ...) are not created by this layer; to
# block on one as well, add its UUID from the dashboard to gateway_dlp_profile_ids.
gateway_dlp_profile_keys = ["internal_identifiers"]
gateway_dlp_profile_ids  = []

# EDIT the patterns. Custom DLP profiles, created and owned by this layer.
#
# Every pattern here is matched against every inspected upload and form post,
# so a loose one blocks legitimate work estate-wide. A pattern that can match an
# empty string fails the plan for exactly that reason. Start with
# allowed_match_count above zero, read the Gateway logs, then tighten.
gateway_dlp_profiles = {
  internal_identifiers = {
    name        = "Internal identifiers"
    description = "Project codes and staff numbers that should not leave the organisation in bulk"

    # One stray reference in an email is normal; a spreadsheet of them is not.
    allowed_match_count = 5

    entries = [
      {
        name        = "Project code"
        regex       = "PRJ-[0-9]{6}"
        description = "Internal project reference, e.g. PRJ-123456"
      },
      {
        name        = "Staff number"
        regex       = "\\bEMP[0-9]{7}\\b"
        description = "HR staff number, e.g. EMP1234567"
      },
    ]
  }
}

# Zero Trust lists, read by policies below through their *_list_keys
# selectors. A list's entries change what every policy reading it matches,
# without those policies appearing in the plan.
gateway_lists = {
  # EDIT: a placeholder for an externally maintained feed. Read by
  # block_threat_feed_domains at DNS precedence 1070.
  threat_feed_domains = {
    name        = "Threat feed domains"
    type        = "DOMAIN"
    description = "Domains from the security team's threat intelligence feed, blocked at DNS"
    items = [
      { value = "example.net", description = "Placeholder - replace with feed entries" },
    ]
  }
}

# Sites whose DNS is filtered without the Cloudflare One client: an office
# router or a guest network pointing at Gateway's resolvers. Devices on the
# client resolve through the account's default location and need nothing here.
#
# EDIT each site's networks: its PUBLIC egress range as Cloudflare sees it, not
# its internal addressing. On the shared resolver addresses that range is the
# only thing tying a query to the site.
gateway_dns_locations = {
  head_office = {
    name     = "Head office"
    networks = ["203.0.113.0/24"]

    # IPv4 for the office router; DoH for laptops off-site, behind an identity
    # token so the endpoint is not open to whoever learns its URL.
    endpoints = {
      ipv4 = { enabled = true }
      doh  = { enabled = true, require_token = true }
    }
  }

  guest_wifi = {
    name     = "Guest Wi-Fi"
    networks = ["198.51.100.128/25"]

    endpoints = {
      ipv4 = { enabled = true }
    }
  }
}

# Executables and archives are detonated in Cloudflare's sandbox before delivery.
# Kept short: quarantine makes the user wait for the scan. The sandbox accepts a
# fixed set of formats and "dll" and "scr" are not among them.
gateway_quarantine_file_types = ["exe", "zip", "rar"]

# Acceptable use rather than security, so there is no default that suits every
# organisation. Populate it and add "block_disallowed_content" to
# gateway_baseline_policies to switch the baseline content rule on. 
# Example Categories: "Adult Themes", "Gambling", "Violence", "Weapons" etc.
gateway_blocked_content_categories = []

# Account policies
gateway_policies = {

  # DNS Policies

  # DNS filtering is not a control a determined client has to cooperate with.
  # A browser or a piece of malware that speaks DNS-over-HTTPS to somebody else's
  # resolver never asks Gateway, so every policy in this builder is skipped.
  # This rule removes the resolvers by name; the network rules at 2040 and 2050
  # remove the ones reached by address.
  block_public_dns_resolvers = {
    name        = "Block third-party DNS resolvers"
    type        = "dns"
    action      = "block"
    precedence  = 1000
    description = "DNS-over-HTTPS and DNS-over-TLS providers, which a client can use to route around every other rule in this builder"

    # `domains` matches the domain and every subdomain of it.
    match = {
      domains = [
        "dns.google",
        "cloudflare-dns.com",
        "one.one.one.one",
        "dns.quad9.net",
        "doh.opendns.com",
        "dns.nextdns.io",
        "dns.adguard-dns.com",
        "doh.cleanbrowsing.org",
        "doh.dns.sb",
        "dns.alidns.com",
      ]
    }

    settings = {
      block_reason       = "DNS resolution must go through your organisation's resolver."
      block_page_enabled = true
    }
  }

  # Newly registered and newly seen domains
  block_newly_registered_domains = {
    name        = "Block newly registered domains"
    type        = "dns"
    action      = "block"
    precedence  = 1010
    description = "Domains registered or first seen in the last 30 days, before any reputation exists for them"

    match = {
      content_categories = ["New Domains", "Newly Seen Domains"]
    }

    settings = {
      block_reason       = "This domain was registered too recently to be trusted."
      block_page_enabled = true
    }
  }

  # Peer to Peer File Sharing Block Policy
  block_peer_to_peer = {
    name        = "Block peer-to-peer file sharing"
    type        = "dns"
    action      = "block"
    precedence  = 1020
    description = "Peer-to-peer trackers and clients. Tor and the commercial VPN providers are already covered by the Anonymizer security category in the baseline"

    match = {
      content_categories = ["Peer-to-Peer"]
    }

    settings = {
      block_reason       = "Peer-to-peer file sharing is not permitted on this network."
      block_page_enabled = true
    }
  }

  # Aggressive Blocking of Known Bad Domains - Not designed for mass URL Deployment
  block_known_bad_domains = {
    name        = "Block known bad domains"
    type        = "dns"
    action      = "block"
    precedence  = 1030
    description = "Domains this account has decided not to resolve, beyond what the security categories already cover"

    # Use `hosts` for one exact name rather than a domain and its subdomains.
    match = {
      domains = ["a-really-bad-website.net"]
    }

    settings = {
      block_reason       = "This domain is blocked by your organisation."
      block_page_enabled = true
    }
  }

  # Domains from the threat feed list above. The policy holds only the list's
  # UUID, so the security team's entries change what this blocks without this
  # policy appearing in a plan.
  block_threat_feed_domains = {
    name        = "Block threat feed domains"
    type        = "dns"
    action      = "block"
    precedence  = 1070
    description = "Domains on the threat intelligence list, matched with every subdomain"

    match = {
      domain_list_keys = ["threat_feed_domains"]
    }

    settings = {
      block_reason       = "This domain is on your organisation's threat list."
      block_page_enabled = true
    }
  }

  # Scoped by where the query arrived rather than by what it asks for: every
  # search engine lookup from the guest network gets SafeSearch, and the office
  # on the same building's other network does not.
  enforce_safesearch_on_guest_wifi = {
    name        = "Enforce SafeSearch on guest Wi-Fi"
    type        = "dns"
    action      = "safesearch"
    precedence  = 1080
    description = "SafeSearch for every query arriving through the guest Wi-Fi DNS location"

    match = {
      dns_location_keys = ["guest_wifi"]
    }
  }

  # Acceptable use rather than security, and off by default because it is the one
  # rule here that people will notice. Working hours on weekdays only.
  #
  # A DNS policy rather than HTTP because Cloudflare only honours a schedule on
  # dns and resolver policies.
  block_streaming_during_work_hours = {
    name        = "Block streaming during work hours"
    type        = "dns"
    action      = "block"
    precedence  = 1100
    description = "Bandwidth management rather than security"
    enabled     = false

    match = {
      domains = ["example.com"]
    }

    schedule = {
      time_zone = "Europe/London"
      mon       = "09:00-12:30,13:30-17:30"
      tue       = "09:00-12:30,13:30-17:30"
      wed       = "09:00-12:30,13:30-17:30"
      thu       = "09:00-12:30,13:30-17:30"
      fri       = "09:00-12:30,13:30-17:30"
    }

    settings = {
      block_reason       = "Streaming is not permitted during working hours."
      block_page_enabled = true
    }
  }

  # =============================================================================
  # NETWORK (L4) - ports, protocols, addresses and the TLS SNI.
  # 
  # The allow/block pairs below are the shape to copy: Gateway stops at the first
  # allow or block that matches, so an exemption is a policy with a lower
  # precedence than the block it carves out of, not a negation inside the block.

  # EDIT: the relay address.
  allow_sanctioned_smtp_relay = {
    name        = "Allow the sanctioned SMTP relay"
    type        = "network"
    action      = "allow"
    precedence  = 2000
    description = "Mail submission to the relay the organisation runs"

    match = {
      destination_ip_cidrs = ["203.0.113.25/32"]
      destination_ports    = [587]
      protocols            = ["tcp"]
    }
  }

  block_direct_smtp = {
    name        = "Block direct outbound SMTP"
    type        = "network"
    action      = "block"
    precedence  = 2010
    description = "Outbound mail that does not go through the relay - the usual sign of a compromised host or an application nobody registered"

    match = {
      destination_ports = [25, 465, 587]
      protocols         = ["tcp"]
    }

    settings = {
      block_reason = "Outbound mail must go through the organisation's relay."
    }
  }

  # EDIT: the bastion ranges, before the block below it is applied to an estate
  # that administers anything over SSH or RDP. As shipped this allows a
  # documentation range, which permits nothing real - the effect is that 2030
  # blocks all outbound administrative traffic.
  allow_sanctioned_admin_endpoints = {
    name        = "Allow sanctioned administrative endpoints"
    type        = "network"
    action      = "allow"
    precedence  = 2020
    description = "SSH and RDP to the jump hosts the organisation operates, exempted from the block below"

    match = {
      destination_ip_cidrs = ["198.51.100.0/24"]
      destination_ports    = [22, 3389]
      protocols            = ["tcp"]
    }
  }

  # Reverse shells leave over 22, ransomware moves over 445, and Telnet carries
  # its credentials in clear text. None of the four has a legitimate destination
  # on the public internet that is not a jump host somebody registered above.
  block_insecure_admin_ports = {
    name        = "Block outbound administrative ports"
    type        = "network"
    action      = "block"
    precedence  = 2030
    description = "SSH, Telnet, SMB and RDP bound for arbitrary internet hosts"

    match = {
      destination_ports = [22, 23, 445, 3389]
      protocols         = ["tcp"]
    }

    settings = {
      block_reason = "Administrative protocols may only be used towards the organisation's jump hosts."
    }
  }

  # DNS-over-TLS and DNS-over-QUIC both use 853, and neither has a use on an estate whose resolver is Cloudflare One.
  block_encrypted_dns_transports = {
    name        = "Block DNS-over-TLS and DNS-over-QUIC"
    type        = "network"
    action      = "block"
    precedence  = 2040
    description = "Encrypted DNS to a resolver that is not Gateway, on the transport that does not need a hostname to work"

    match = {
      destination_ports = [853]
      protocols         = ["tcp", "udp"]
    }

    settings = {
      block_reason = "DNS resolution must go through your organisation's resolver."
    }
  }

  # The other half of the resolver problem: a client that dials 8.8.8.8 or
  # 1.1.1.1 directly never resolves a hostname, so the DNS rule at 1000 never
  # sees it. Port 443 is here because that is the DoH port; port 53 because
  # plaintext DNS to a third party is the same bypass with less effort.
  #
  # Confirm that on a pilot device before a wide rollout.
  block_third_party_resolver_addresses = {
    name        = "Block third-party resolvers by address"
    type        = "network"
    action      = "block"
    precedence  = 2050
    description = "The public resolver addresses, on both the DNS and the DNS-over-HTTPS port, for clients that skip resolution entirely"

    match = {
      destination_ip_cidrs = [
        "8.8.8.8/32",
        "8.8.4.4/32",
        "1.1.1.1/32",
        "1.0.0.1/32",
        "9.9.9.9/32",
        "149.112.112.112/32",
        "208.67.222.222/32",
        "208.67.220.220/32",
        "94.140.14.14/32",
        "94.140.15.15/32",
      ]
      destination_ports = [53, 443]
      protocols         = ["tcp", "udp"]
    }

    settings = {
      block_reason = "DNS resolution must go through your organisation's resolver."
    }
  }

  # Tor relays and the BitTorrent range. Ports are a weak signal on their own -
  # both protocols can be run anywhere, but this catches the common misconfigurations
  block_p2p_and_tor_ports = {
    name        = "Block peer-to-peer and Tor ports"
    type        = "network"
    action      = "block"
    precedence  = 2060
    description = "The default BitTorrent range and the Tor relay and SOCKS ports"

    match = {
      destination_ports = [
        6881, 6882, 6883, 6884, 6885, 6886, 6887, 6888, 6889,
        9001, 9030, 9050, 9051,
      ]
      protocols = ["tcp", "udp"]
    }

    settings = {
      block_reason = "Peer-to-peer and anonymising tunnels are not permitted on this network."
    }
  }

  # =============================================================================
  # HTTP - The decrypted L7 request.

  # Inspection is decided before anything else, in the order these two are written:
  # The first policy that matches decides whether the connection is decrypted.
  inspect_saas_authentication_endpoints = {
    name        = "Inspect SaaS authentication endpoints"
    type        = "http"
    action      = "on"
    precedence  = 3000
    description = "Sign-in endpoints stay decrypted so tenant restriction headers can be added to them, even though the rest of the application is bypassed below"

    match = {
      hosts = [
        "login.microsoftonline.com",
        "login.microsoft.com",
        "login.windows.net",
        "accounts.google.com",
      ]
    }
  }

  # Microsoft 365 outside the sign-in endpoints: certificate pinning and
  # client-side TLS behaviour break under inspection, so it is bypassed.
  bypass_trusted_applications = {
    name        = "Do not inspect trusted applications"
    type        = "http"
    action      = "off"
    precedence  = 3010
    description = "TLS inspection bypass for applications that cannot tolerate it"

    match = {
      applications = ["Microsoft 365"]
    }
  }

  # DO NOT ENABLE YET. Neither the layer nor the lz-gateway module has an
  # add_headers setting, and Terraform drops the unknown attribute without an
  # error, so enabling this creates a plain allow that sends no headers. Kept
  # as the intended shape until the module supports it.
  #
  # Once it does: EDIT the tenant, then set enabled = true. Shipped off because a
  # wrong tenant here is not a misconfiguration that goes unnoticed - it is every
  # Microsoft sign-in on the estate refused.
  #
  # Microsoft reads these headers to decide which tenants a sign-in may use, so
  # Gateway adding them is what stops a corporate device signing into a personal
  # or a supplier's Microsoft 365 account. Restrict-Access-To-Tenants lists the
  # permitted tenants; Restrict-Access-Context is the tenant ID whose policy
  # applies - yours.
  #
  # This is an allow, so it is terminal for these hosts: no HTTP policy below it
  # is reached for a Microsoft sign-in. That is intended here, and it is the
  # thing to check before adding hosts to it.
  restrict_microsoft_365_tenants = {
    name        = "Restrict Microsoft 365 to corporate tenants"
    type        = "http"
    action      = "allow"
    precedence  = 3020
    description = "Tenant restriction headers injected into Microsoft sign-in, so a corporate device cannot sign into a personal or third-party tenant"
    enabled     = false

    match = {
      hosts = [
        "login.microsoftonline.com",
        "login.microsoft.com",
        "login.windows.net",
      ]
    }

    settings = {
      add_headers = {
        "Restrict-Access-To-Tenants" = ["contoso.onmicrosoft.com"]
        "Restrict-Access-Context"    = ["00000000-0000-0000-0000-000000000000"]
      }
    }
  }

  # DO NOT ENABLE YET, for the same reason as above: the headers are dropped, so
  # this would be a bare allow on google.com that restricts nothing.
  #
  # Once supported: EDIT the domain, then set enabled = true. The wrong value
  # locks the estate out of Google rather than failing quietly.
  #
  # Google applies the restriction across its properties rather than only at the
  # sign-in page, which is why this matches the domain and every subdomain of it.
  # That breadth is also why it is worth being deliberate: an allow on
  # google.com means no HTTP policy below this one applies to Google at all,
  # including the download and upload blocks at 3110 to 3130.
  restrict_google_workspace_tenants = {
    name        = "Restrict Google Workspace to corporate domains"
    type        = "http"
    action      = "allow"
    precedence  = 3030
    description = "X-GoogApps-Allowed-Domains injected into Google traffic, so a corporate device cannot sign into a personal Google account"
    enabled     = false

    match = {
      domains = ["google.com"]
    }

    settings = {
      add_headers = {
        "X-GoogApps-Allowed-Domains" = ["contoso.com"]
      }
    }
  }

  # EDIT: the mirrors this estate actually installs software from. Sits above the
  # download block so that a sanctioned source is still usable - and note that
  # this exempts those domains from everything below it, not only from the
  # download block. The baseline quarantine rule at HTTP precedence 60 still
  # applies, so an executable from these domains is still detonated first.
  allow_sanctioned_software_sources = {
    name        = "Allow downloads from sanctioned software sources"
    type        = "http"
    action      = "allow"
    precedence  = 3100
    description = "The download mirrors and vendor sites the organisation installs software from, exempted from the executable block below"

    match = {
      domains = ["example.org"]
    }
  }

  # Execution payloads from arbitrary web sources. The scripting formats matter
  # as much as the installers here: a .ps1 or a .vbs is the first stage of most
  # of what arrives by browser.
  #
  # Cloudflare matches a fixed set of file types, so an extension it does not
  # recognise is rejected at apply rather than silently ignored.
  block_high_risk_downloads = {
    name        = "Block high-risk file downloads"
    type        = "http"
    action      = "block"
    precedence  = 3110
    description = "Installers and scripting payloads downloaded from anywhere that is not a sanctioned source"

    match = {
      download_file_types = ["exe", "msi", "iso", "ps1", "vbs", "bat"]
    }

    settings = {
      block_reason = "Executable downloads are only permitted from the organisation's sanctioned software sources."
    }
  }

  # Corporate material pasted or uploaded into a tool nobody has assessed. The
  # block is on the upload rather than on the site, so reading and asking
  # questions still works and putting a document into it does not.
  #
  # If "Generative AI" does not resolve against this account's catalogue, the
  # plan prints the applications Cloudflare does publish - the alternative is to
  # name the individual tools, or to match `content_categories` instead.
  block_uploads_to_generative_ai = {
    name        = "Block uploads to unsanctioned generative AI"
    type        = "http"
    action      = "block"
    precedence  = 3120
    description = "Document and source uploads into generative AI tools the organisation has not assessed"

    match = {
      applications      = ["Generative AI"]
      upload_file_types = ["pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "txt", "csv", "zip"]
    }

    settings = {
      block_reason = "Uploading files to this tool is not permitted. Use an approved service."
    }
  }

  block_uploads_to_unmanaged_storage = {
    name        = "Block uploads to unmanaged storage"
    type        = "http"
    action      = "block"
    precedence  = 3130
    description = "Files leaving for storage the organisation does not control"

    # Destination terms are OR'd; the file-type constraint is AND'd against them.
    match = {
      domains           = ["example.org"]
      upload_file_types = ["pdf", "docx", "xlsx"]
    }

    settings = {
      block_reason = "Files may only be uploaded to storage the organisation manages."
    }
  }

  # The softer half of the newly-registered-domain problem. Isolation renders the
  # page in Cloudflare's browser and streams the result, so a drive-by exploit
  # runs somewhere that is not the endpoint and the user still gets to the site.
  #
  # Needs Browser Isolation on the account's Zero Trust plan; without it the
  # policy applies and the traffic is not isolated.
  isolate_low_reputation_sites = {
    name        = "Isolate low-reputation sites"
    type        = "http"
    action      = "isolate"
    precedence  = 3200
    description = "New, newly seen and parked domains rendered in Cloudflare's browser rather than on the endpoint"

    match = {
      content_categories = ["New Domains", "Newly Seen Domains", "Parked & For Sale Domains"]
    }
  }

  isolate_contractor_browsing = {
    name        = "Isolate contractor browsing"
    type        = "http"
    action      = "isolate"
    precedence  = 3210
    description = "Contractors browse through Browser Isolation, so nothing executes on their device"

    # No traffic selector at all: this policy is scoped by who the user is rather
    # than by where they are going.
    identity = {
      user_group_names = ["Contractors"]
    }
  }
}
