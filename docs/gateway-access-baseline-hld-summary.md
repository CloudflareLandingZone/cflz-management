# Cloudflare Landing Zone: Gateway and Access baseline (source material for HLD)

Summary of the Cloudflare One Gateway (Secure Web Gateway) and Access rules as implemented, for use when filling in the Zero Trust / SSE section of a High-Level Design. Written from the code at `main` @ `4ae43c7` on 2026-10-27, with the Gateway lists, DLP profiles and DNS locations added on 2026-11-24, and the Gateway sample accounts, imports and known issues updated on 2026-12-18. Where this document and the code disagree, the code wins.

**Source of truth:**

- Gateway layer: `deployment/layers/gateway/`
  - Baseline catalogue: `locals.gateway.tf`
  - Assembly and name resolution: `locals.tf`, `catalogue_lookup.tf`
  - Guards: `preflight.tf`
  - Platform defaults: `defaults.auto.tfvars`
  - Lists, DLP profiles, DNS locations: `lists.tf`, `dlp_profiles.tf`, `dns_locations.tf`
  - Adopting existing settings and policies: `imports.tf`
- Gateway module: `CloudflareLandingZone/lz-gateway/cloudflare` on the Terraform Registry (repository `terraform-cloudflare-lz-gateway`), at the version pinned in `gateway.tf`
  - Expression compiler and policy guards: `locals.tf`, `main.tf`
  - Account settings and inspection CA: `settings.tf`, `certificate.tf`, `locals.settings.tf`
- Modules the gateway layer also calls: `lz-zerotrust-list`, `lz-dlp-profile`, `lz-dns-location` (same Registry namespace)
- Access layer: `deployment/layers/zerotrust/`
  - Assembly: `locals.tf`
  - Guards: `preflight.tf`
  - Platform defaults: `defaults.auto.tfvars`
- Access module: `CloudflareLandingZone/lz-zerotrust/cloudflare` (repository `terraform-cloudflare-lz-zerotrust`)
- Per-account config: `deployment/accounts/<account>/gateway.tfvars` and `zerotrust.tfvars`

The account values in sections A6 and B6 are sample/placeholder data (RFC 5737 IPs, example.com, zeroed UUIDs).

## 0. What "baselined" means in each layer

The two layers are built differently, and the HLD should not describe them the same way.

- **Gateway has a rule catalogue.** Eight platform policies are defined once in `locals.gateway.tf`. Each account opts in by name through `gateway_baseline_policies`. They sit in a reserved precedence band below 100, so account rules cannot get in front of them. Platform guardrails sit on top.
- **Access has no rule catalogue.** The platform baseline is the organisation-level defaults (session lengths, seat expiry, service token lifetime) and the plan-time guardrails (for example, `bypass` is refused). Every identity provider, group, policy and application comes from the account tree. The account_a sample is the de facto template.

# Part A: Gateway

## A1. Design model

- **One module instance per account.** Gateway is account-scoped, so no zone is involved.
- **Five builders are managed:** `dns`, `network`, `http`, `resolver` and `egress`. Each is its own pipeline; an action or selector from another builder fails the plan.
- **Policy set = selected baseline policies + account `gateway_policies`**, concatenated into one list for the module.
- **Names, not IDs.** Categories and applications are named in config and resolved at plan time against the account's own Cloudflare catalogue (`cloudflare_zero_trust_gateway_categories_list`, and `cloudflare_zero_trust_gateway_app_types_list` with `max_items = 10000` to avoid silent truncation). A name that does not resolve fails the plan. Lists, custom DLP profiles and DNS locations created by the layer are named by key and resolved to their UUIDs. Predefined and dashboard-built DLP profiles are the exception: they are referenced by UUID because no data source resolves them by name.
- **Compiled expressions.** Account trees never write wirefilter. The module compiles `match` selectors into:
  - `(destination terms OR'd) and (each constraint AND'd)`
  - Destination terms: `domains`, `hosts`, `sni_domains`, `sni_hosts`, `applications`, `content_categories`, `security_categories`, `destination_ip_cidrs`, and one term per list named in `domain_list_keys`, `host_list_keys`, `sni_domain_list_keys`, `sni_host_list_keys`, `url_list_keys` or `destination_ip_list_keys` (compiled as `in $<list uuid>`)
  - Constraints: `source_ip_cidrs` OR'd with `source_ip_list_keys`, `destination_ports`, `protocols`, `http_methods`, `dlp_profile_keys` / `dlp_profile_ids`, `dns_location_keys` (`dns.location in {…}`, DNS only)
  - `upload_file_types` and `download_file_types` are OR'd with each other, then AND'd with the rest
  - `negate` inverts the whole traffic expression
  - `identity` terms (`user_emails`, `user_group_names`, `user_group_emails`, `user_group_ids`, `user_email_list_keys`) are OR'd
  - Raw `traffic_expression`, `identity_expression` and `device_posture_expression` are escape hatches. They replace the compiled expression for that dimension; setting both is refused.
- **Precedence.** Gateway walks each builder in ascending precedence and stops at the first allow or block that matches. Precedence must be **unique across the whole account, all builders together** (module precondition; Cloudflare returns 409 otherwise). Precedence below `reserved_precedence_ceiling` (100) belongs to the baseline and is refused for account policies.
- **Policy identity.** The module keys policies by lowercased `name`. Renaming a policy destroys and recreates it. The `gateway_policies` key is a handle for the layer's checks only, so renaming it changes nothing at Cloudflare.
- **Account settings are a singleton.** `gateway_settings` (TLS decryption, inspection mode, antivirus, sandbox, block page, etc.) defaults to `null`, which leaves the Zero Trust dashboard authoritative. When it is set, `imports.tf` adopts the existing object (import id: the account ID) instead of the first apply overwriting it. Setting it back to `null` leaves the last configuration at Cloudflare.
- **Adopting dashboard policies.** `gateway_policy_import_ids` maps a policy `name` to an existing rule ID, and `imports.tf` imports it (`<account_id>/<rule_id>`). Lists, DLP profiles, DNS locations and the inspection CA are not imported.
- **Inspection CA.** `gateway_inspection_certificate` optionally generates and activates the root CA Gateway presents (default validity 1,826 days, `create_before_destroy`). Distributing that root to devices is out of scope for Terraform.

## A2. Global parameters (effective platform defaults)

| Variable | Effective default | Purpose |
|---|---|---|
| `gateway_baseline_policies` | `[]` (set per account) | Which catalogue entries the account opts into |
| `gateway_security_categories` | `"Command and Control & Botnet"`, `"Malware"` | Feeds both security-threat baselines. The variable default is `[]`; `defaults.auto.tfvars` sets these two |
| `gateway_blocked_content_categories` | `[]` | Acceptable-use decision, so no platform default |
| `gateway_bypass_applications` | `[]` | Applications exempt from TLS inspection. Account-level decision |
| `gateway_bypass_application_types` | `[]` | Application types (for example `"Do Not Inspect"`) exempt from TLS inspection. Account-level decision, and a broad one: a type can hold well over a hundred applications |
| `gateway_dlp_profile_keys` | `[]` | Keys into `gateway_dlp_profiles` for the baseline DLP rule |
| `gateway_dlp_profile_ids` | `[]` | UUIDs of predefined or dashboard-built DLP profiles for the baseline DLP rule |
| `gateway_lists` | `{}` | Zero Trust lists, per account |
| `gateway_dlp_profiles` | `{}` | Custom DLP profiles and their patterns, per account |
| `gateway_dns_locations` | `{}` | Gateway DNS locations (sites), per account |
| `gateway_quarantine_file_types` | `[]` | Must be one of: exe, pdf, doc, docm, docx, rtf, ppt, pptx, xls, xlsm, xlsx, zip, rar |
| `reserved_precedence_ceiling` | `100` | Precedence below this is baseline-only |
| `restricted_actions` | `[]` | Gateway actions refused for account and baseline policies. `["off"]` therefore also refuses the baseline bypass rules |
| `default_block_notification` | `enabled = true`, msg "This request was blocked by your organisation's internet policy." | WARP client notification for every block policy that sets none of its own (baseline and account). Variable default is `null`; no `support_url` is set |
| `default_untrusted_cert_action` | `error` | Applied to every account HTTP **allow** policy that sets nothing, so dashboard edits show as drift |
| `allow_dlp_payload_logging` | `false` | Guard: storing matched DLP content in logs |
| `allow_disabling_dnssec_validation` | `false` | Guard: per-policy DNSSEC opt-out |
| `allow_untrusted_certificate_pass_through` | `false` | Guard: silently serving sites with invalid certificates |
| `allow_uninspected_http_policies` | `false` | Guard: account or baseline HTTP policies while TLS decryption is off or unmanaged |
| `allow_antivirus_fail_closed` | `false` | Guard: blocking every file that could not be scanned |
| `gateway_settings` | `null` (unmanaged) | Account-level Gateway configuration |
| `gateway_inspection_certificate` | `null` (unmanaged) | Generate and activate the inspection CA |
| `gateway_policy_import_ids` | `{}` | Dashboard policies to adopt, by `name` → existing rule ID |

## A3. Baseline catalogue

All entries are enabled, apply to every user and device (no identity, posture, schedule or expiry scope), and have the default block notification attached when the action is `block`.

| Key | Dashboard name | Builder | Action | Precedence | Compiled match | Requires |
|---|---|---|---|---|---|---|
| `block_security_threats` | Baseline - block security threats (DNS) | dns | block | 10 | `any(dns.security_category[*] in {…})` | `gateway_security_categories`. Block page on |
| `bypass_trusted_application_types` | Baseline - do not inspect trusted application types | http | off (Do Not Inspect) | 15 | `any(app.type.ids[*] in {…})` | `gateway_bypass_application_types` |
| `bypass_trusted_applications` | Baseline - do not inspect trusted applications | http | off (Do Not Inspect) | 20 | `any(app.ids[*] in {…})` | `gateway_bypass_applications` |
| `block_security_threats_http` | Baseline - block security threats (HTTP) | http | block | 30 | `any(http.request.uri.security_category[*] in {…})` | `gateway_security_categories` |
| `block_disallowed_content` | Baseline - block disallowed content categories | dns | block | 40 | `any(dns.content_category[*] in {…})` | `gateway_blocked_content_categories`. Block page on |
| `block_disallowed_content_http` | Baseline - block disallowed content categories (HTTP) | http | block | 45 | `any(http.request.uri.content_category[*] in {…})` | `gateway_blocked_content_categories` |
| `block_dlp_matches` | Baseline - block DLP matches | http | block | 50 | `any(dlp.profiles[*] in {…})` | `gateway_dlp_profile_keys` and/or `gateway_dlp_profile_ids` |
| `quarantine_risky_downloads` | Baseline - quarantine risky downloads | http | quarantine | 60 | `any(http.download.file.types[*] in {…})` | `gateway_quarantine_file_types` (also sent as the quarantine file-type setting) |

**Block reasons shown to users:**

- Security threats (DNS and HTTP): "This site is categorised as a security threat."
- Disallowed content: "This site is in a category the organisation does not permit."
- DLP: "This request contained data the organisation does not permit to be sent to this destination."

**Evaluation order by builder:**

- **DNS:** 10 security threats → 40 disallowed content → account DNS policies (100+)
- **HTTP:** 15 Do Not Inspect (types) → 20 Do Not Inspect (applications) → 30 security threats → 45 disallowed content → 50 DLP → 60 quarantine → account HTTP policies (100+)
- **Network:** no baseline entries. Account network policies only (100+)

**Why the security and content categories appear twice:** a DNS policy only sees queries sent to Gateway's resolver. A browser or malware using DNS-over-HTTPS to a third-party resolver never asks it. The HTTP policy sees the connection either way, provided TLS decryption is on.

## A4. Plan-time guardrails (preconditions)

**Layer (`preflight.tf`).** The plan fails when:

- a category name does not resolve against the account catalogue (the error lists every valid name);
- an application name does not resolve (the error gives the catalogue size and up to 40 near matches);
- a selected baseline's parameter list is empty (an empty set renders as `in {}`, which Cloudflare rejects);
- an account policy uses a precedence below `reserved_precedence_ceiling`;
- an account or baseline policy uses an action in `restricted_actions`;
- an account policy enables DLP payload logging without `allow_dlp_payload_logging`;
- an account policy disables DNSSEC validation without `allow_disabling_dnssec_validation`;
- account or selected baseline HTTP policies (other than `off`) exist while TLS decryption is off or `gateway_settings` is unmanaged, without `allow_uninspected_http_policies`;
- a policy or `default_untrusted_cert_action` uses `pass_through` without `allow_untrusted_certificate_pass_through`;
- a policy names a list, DLP profile or DNS location key the account does not define (`gateway_dlp_profile_keys` included);
- a policy reads a list through a selector its type does not suit (DOMAIN for domain/host/SNI, IP for IP, URL for URL, EMAIL for identity email);
- more than one DNS location sets `client_default`.

**Module, on every policy.** The plan fails when:

- an action does not exist for the builder (DNS: allow, block, override, safesearch, ytrestricted; network: allow, block, l4_override; HTTP: allow, block, off, on, scan, noscan, isolate, noisolate, quarantine, redirect);
- a selector does not exist for the builder (for example ports on DNS, `domains` on network, DLP outside HTTP);
- two policies share a precedence, in any builder;
- a policy has no selector at all and `match_all_traffic` is not set;
- `match_all_traffic` is combined with allow, off, noscan or noisolate;
- a Do Not Inspect policy matches on something only visible after decryption (DLP, methods, file types, URL lists);
- a DLP match is combined with off or noscan;
- a structured matcher and a raw expression are set for the same dimension;
- an action is missing its setting (redirect target, quarantine file types, L4 override, DNS override);
- a setting is given to a builder that ignores it.

**Module, on account settings (only when `gateway_settings` is set).** The plan fails when:

- HTTP policies (other than `off`) exist while `tls_decrypt.enabled` is false, unless `allow_uninspected_http_policies`;
- `body_scanning` is set while TLS decryption is off;
- `antivirus.fail_closed = true` without `allow_antivirus_fail_closed`;
- the module is asked to generate a CA while `settings.certificate.id` names another one.

**Input validation also checks:**

- policy keys match `^[a-z0-9_]+$` and policy names are unique;
- `type` is dns, network or http;
- baseline names exist in the catalogue and are not repeated;
- DLP profile IDs are UUIDs;
- quarantine file types are in the sandbox list;
- `restricted_actions` entries are real Gateway actions;
- `default_untrusted_cert_action` is pass_through, block or error;
- list, DLP profile and DNS location keys match `^[a-z0-9_]+$` and their names are unique.

**Lists (`lz-zerotrust-list`).** The plan fails when an entry does not fit the list type (IP, hostname, email, URL without a trailing slash, AAGUID, serial), an IP entry is not in the canonical form Cloudflare stores, an entry is duplicated (DOMAIN and EMAIL compared lower-cased), the list is empty, or it exceeds `max_items` (1,000).

**DLP profiles (`lz-dlp-profile`).** The plan fails when the profile has no entries or every entry is disabled, two entries share a name, a pattern does not compile under RE2, or a pattern matches the empty string (and so every request body). `allowed_match_count` must be 0 to 1,000.

**DNS locations (`lz-dns-location`).** The plan fails when every endpoint is off, the IPv4 endpoint is on with no source `networks` and no dedicated address pair, a source network is wider than /24 or off its boundary, or an IPv6, DoH or DoT endpoint answers any source (DoH without `require_token`) and `allow_unrestricted_endpoints` is not set.

## A5. Tenant extension points

- **`gateway_policies`**: dns, network and http policies at precedence 100 and above, with `match`, `identity`, `device_posture_check_ids`, raw expressions, `schedule`, `expiration` and `settings`.
- **Baseline parameters**: the five lists in A2, plus `gateway_dlp_profile_keys`.
- **`gateway_lists`, `gateway_dlp_profiles`, `gateway_dns_locations`**: Zero Trust lists, custom DLP profiles and DNS locations, read by policies through key selectors.
- **`gateway_settings`**: TLS decryption, inspection mode, protocol detection, body scanning, antivirus, sandbox, block page, activity log, browser isolation, extended email matching, FIPS, max TTL.
- **`gateway_inspection_certificate`**.

`identity.user_group_names` uses the names the IdP sends. For Entra ID that needs `support_groups = true` on the provider in the zerotrust layer.

## A6. Sample account deployments

### account_a

**Baseline selected:** `block_security_threats`, `block_security_threats_http`, `block_dlp_matches`, `quarantine_risky_downloads`.

- **Security categories (overrides platform default):** Command and Control & Botnet, Malware, Phishing, Cryptomining, Spyware, Spam, DGA Domains, DNS Tunneling, Anonymizer.
- **DLP profiles:** the baseline blocks on `internal_identifiers` by key, a custom profile with two placeholder patterns (`PRJ-[0-9]{6}`, `\bEMP[0-9]{7}\b`) and `allowed_match_count = 5`. No predefined profile is named. EDIT the patterns.
- **Lists:** `threat_feed_domains` (DOMAIN, placeholder example.net), read by `block_threat_feed_domains`.
- **DNS locations:** `head_office` (203.0.113.0/24, IPv4 plus DoH with `require_token`) and `guest_wifi` (198.51.100.128/25, IPv4 only). EDIT the networks.
- **Quarantine file types:** exe, zip, rar.
- **Not selected:** `block_disallowed_content` (no content categories set) and `bypass_trusted_applications` (the bypass is done by an account policy at HTTP 3010 instead).
- **`gateway_settings`:** `tls_decrypt.enabled = true`, with `gateway_inspection_certificate = {}` so the module generates and activates the CA. The file's comments ask for a two-step rollout on a real account: certificate first with `allow_uninspected_http_policies = true`, then decryption once every device trusts the root. `imports.tf` adopts the existing settings object on the first apply.

**Precedence bands.** Unique account-wide, so each builder has its own band: DNS 1000–1199, network 2000–2999, HTTP 3000–3399.

**DNS policies**

| Key | Name | Action | Prec. | Match |
|---|---|---|---|---|
| `block_public_dns_resolvers` | Block third-party DNS resolvers | block | 1000 | domains: dns.google, cloudflare-dns.com, one.one.one.one, dns.quad9.net, doh.opendns.com, dns.nextdns.io, dns.adguard-dns.com, doh.cleanbrowsing.org, doh.dns.sb, dns.alidns.com |
| `block_newly_registered_domains` | Block newly registered domains | block | 1010 | content: New Domains, Newly Seen Domains |
| `block_peer_to_peer` | Block peer-to-peer file sharing | block | 1020 | content: Peer-to-Peer |
| `block_known_bad_domains` | Block known bad domains | block | 1030 | domains: a-really-bad-website.net (placeholder) |
| `block_threat_feed_domains` | Block threat feed domains | block | 1070 | domain list: threat_feed_domains |
| `enforce_safesearch_on_guest_wifi` | Enforce SafeSearch on guest Wi-Fi | safesearch | 1080 | DNS location: guest_wifi |
| `block_streaming_during_work_hours` | Block streaming during work hours | block | 1100 | domain: example.com. **Disabled.** Schedule Europe/London, Mon–Fri 09:00–12:30 and 13:30–17:30 |

**Network policies.** Each allow sits immediately above the block it exempts.

| Key | Name | Action | Prec. | Match |
|---|---|---|---|---|
| `allow_sanctioned_smtp_relay` | Allow the sanctioned SMTP relay | allow | 2000 | 203.0.113.25/32, tcp/587. EDIT |
| `block_direct_smtp` | Block direct outbound SMTP | block | 2010 | tcp 25, 465, 587 |
| `allow_sanctioned_admin_endpoints` | Allow sanctioned administrative endpoints | allow | 2020 | 198.51.100.0/24, tcp 22, 3389. EDIT |
| `block_insecure_admin_ports` | Block outbound administrative ports | block | 2030 | tcp 22, 23, 445, 3389 |
| `block_encrypted_dns_transports` | Block DNS-over-TLS and DNS-over-QUIC | block | 2040 | tcp/udp 853 |
| `block_third_party_resolver_addresses` | Block third-party resolvers by address | block | 2050 | 8.8.8.8, 8.8.4.4, 1.1.1.1, 1.0.0.1, 9.9.9.9, 149.112.112.112, 208.67.222.222, 208.67.220.220, 94.140.14.14, 94.140.15.15 on tcp/udp 53 and 443 |
| `block_p2p_and_tor_ports` | Block peer-to-peer and Tor ports | block | 2060 | tcp/udp 6881–6889, 9001, 9030, 9050, 9051 |

**HTTP policies**

| Key | Name | Action | Prec. | Match | Notes |
|---|---|---|---|---|---|
| `inspect_saas_authentication_endpoints` | Inspect SaaS authentication endpoints | on (inspect) | 3000 | hosts: login.microsoftonline.com, login.microsoft.com, login.windows.net, accounts.google.com | Keeps sign-in decrypted so tenant headers can be added |
| `bypass_trusted_applications` | Do not inspect trusted applications | off | 3010 | application: Microsoft 365 | |
| `restrict_microsoft_365_tenants` | Restrict Microsoft 365 to corporate tenants | allow | 3020 | the three Microsoft login hosts | **Disabled.** Intended to inject `Restrict-Access-To-Tenants` / `Restrict-Access-Context`. See issue 1 |
| `restrict_google_workspace_tenants` | Restrict Google Workspace to corporate domains | allow | 3030 | domain: google.com | **Disabled.** Intended to inject `X-GoogApps-Allowed-Domains`. See issue 1 |
| `allow_sanctioned_software_sources` | Allow downloads from sanctioned software sources | allow | 3100 | domain: example.org | EDIT. Exempts these domains from every HTTP policy below it |
| `block_high_risk_downloads` | Block high-risk file downloads | block | 3110 | download: exe, msi, iso, ps1, vbs, bat | |
| `block_uploads_to_generative_ai` | Block uploads to unsanctioned generative AI | block | 3120 | application "Generative AI" AND upload: pdf, doc, docx, xls, xlsx, ppt, pptx, txt, csv, zip | |
| `block_uploads_to_unmanaged_storage` | Block uploads to unmanaged storage | block | 3130 | domain example.org AND upload: pdf, docx, xlsx | Placeholder domain |
| `isolate_low_reputation_sites` | Isolate low-reputation sites | isolate | 3200 | content: New Domains, Newly Seen Domains, Parked & For Sale Domains | Needs Browser Isolation on the plan |
| `isolate_contractor_browsing` | Isolate contractor browsing | isolate | 3210 | identity: user group "Contractors" | Identity-only, no traffic selector |

Every HTTP allow above gets `untrusted_cert_action = error` from the platform default.

### account_b

- **Baseline selected:** `block_security_threats` only, using the platform default categories (Command and Control & Botnet, Malware). `block_security_threats_http` is left out because TLS decryption is not managed on this account: without it the HTTP rule would see plaintext HTTP alone, and the layer refuses the plan. It belongs in the change that turns inspection on.
- **Account policy:** `block_traffic_from_unknown_ranges` ("Block traffic from unknown source ranges"), network, block, precedence 100. Match is `negate = true` on `source_ip_list_keys = ["corporate_ranges"]`, an IP list holding 198.51.100.0/24 and 192.0.2.0/24, so anything from outside those ranges is blocked.
- **Not used:** content categories, bypass, DLP, quarantine.
- **`gateway_settings`:** not set, so the dashboard stays authoritative and no HTTP policy is defined.

# Part B: Access

## B1. Design model

- **One Zero Trust organisation per account.** Terraform adopts and manages it but cannot create it (the provider uses PUT). The team name is chosen once, out of band. The layer reads the existing organisation at plan time; on an account without one, that read fails the plan. If `zero_trust_team_name` is unset, the existing team name is adopted.
- **Objects:**
  - **Identity providers** (login methods). OAuth client secrets come only from the pipeline (`TF_VAR_identity_provider_secrets`), keyed by the same key.
  - **Service tokens.** The generated secret is held in state and is not a module output.
  - **Access groups**: reusable audiences.
  - **Access policies**: reusable, account-level. A decision plus `include` / `exclude` / `require` rule sets.
  - **Access applications**: attach policies by key, in evaluation order.
- **Rule sets.** Each value in a rule set becomes its own Cloudflare rule. Cloudflare then applies `include` as any-of, `require` as all-of and `exclude` as none-of (see issue 2).
- **Policy order is evaluation order.** The first matching policy decides, so deny policies go first. The layer preserves list order.
- **Identity is the name.** The module keys every object by lowercased `name`, so renaming one destroys and recreates it. Keys are handles only.
- **Application destinations.** `domain` is always prepended to `destinations`, so an application cannot omit its own hostname. `extra_destinations` can be public (hostname/URI, wildcards allowed) or private (hostname, CIDR, protocol, port range, virtual network).
- **Resource tags** for applications are applied after apply by `.github/scripts/resource-tags.sh`, not by the provider.
- **Apply tier 3**, after the tier that creates zones.

## B2. Platform defaults (organisation-level baseline)

Variable defaults and `defaults.auto.tfvars` agree for every entry below.

| Variable | Effective default | Effect |
|---|---|---|
| `default_session_duration` | `24h` | Organisation session length. Policies and applications can override it |
| `default_warp_auth_session_duration` | `24h` | WARP authentication session |
| `user_seat_expiration_inactive_time` | `730h` | Cloudflare's minimum. Frees seats held by inactive users |
| `default_service_token_duration` | `8760h` (1 year) | Applied to tokens that set no duration. `forever` is accepted |
| `restricted_policy_decisions` | `["bypass"]` | Decisions refused at plan time |
| `allowed_email_domains` | `[]` (any domain) | When set, `include` rules may only admit these domains |
| `lock_dashboard_to_read_only` | `false` | Turn on once the account is steady, so this repo is the only route to an Access change |
| `auto_redirect_to_identity` | `false` | Skip the IdP chooser |
| `allow_authenticate_via_warp` | `false` | WARP device identity instead of a browser login |
| `allow_team_name_change` | `false` | Guard against renaming the team domain |
| `login_design` | `null` | Login page branding |

## B3. Policy decisions

| Decision | Meaning | Baseline status |
|---|---|---|
| `allow` | Authenticate, then evaluate the rules | Permitted |
| `deny` | Refuse | Permitted |
| `non_identity` | Match on posture, IP or service token with no login (machine callers) | Permitted |
| `bypass` | No authentication at all | **Refused** by `restricted_policy_decisions` |

## B4. Plan-time guardrails (preconditions)

**Layer (`preflight.tf`).** The plan fails when:

- the account has no team name and none is configured;
- the configured team name differs from the existing one, without `allow_team_name_change` (a rename changes every Access URL and forces WARP re-enrolment);
- a `group_keys`, `service_token_keys`, identity provider key or `policy_keys` reference matches nothing;
- an IdP-bound condition sets both `identity_provider_key` and `identity_provider_id`, or neither;
- a policy uses a restricted decision (`bypass` by default);
- an `include` rule admits an email or domain outside `allowed_email_domains` (only when that list is non-empty);
- an OAuth-type identity provider has no secret in `identity_provider_secrets`;
- a secret exists for an identity provider that does not;
- `resource_tags` for applications are invalid.

**Module.** The plan fails when:

- an `include`, `exclude` or `require` set names no conditions;
- every policy attached to an application is a deny (nobody could reach it);
- a group, service token, IdP or policy name does not resolve (defence in depth behind the layer checks).

**Input validation also checks:**

- keys match `^[a-z0-9_]+$` and names are unique, for identity providers, service tokens, groups, policies and applications;
- `decision` is allow, deny, bypass or non_identity;
- every application attaches at least one policy;
- access groups do not use `group_keys` (it would be a dependency cycle);
- the team name, Go durations and email domains are well-formed.

## B5. Tenant extension points

- **`identity_providers`**, plus `identity_provider_secrets` from the pipeline
- **`service_tokens`**
- **`access_groups`**
- **`access_policies`**: also supports approval groups, purpose justification, isolation and per-policy session length
- **`access_applications`**: all application types the provider supports, plus cookie settings, CORS, `service_auth_401_redirect`, custom deny pages, launcher visibility and IdP restriction

## B6. Sample account deployments

### account_a

- **Organisation:** team `account-a`, name "Account A Internal Applications". All other organisation settings take the platform defaults (24h sessions, dashboard not locked, no email domain restriction).
- **Identity provider:** "Entra ID" (`azureAD`) with `support_groups = true`, `conditional_access_enabled = true`, and SCIM with user and seat deprovisioning.
- **Service token:** "CI Pipeline", 1-year default lifetime.
- **Groups:**
  - "Platform Engineers": Entra group object ID `22222222-…` (placeholder).
  - "Staff": email domain example.com. Not referenced by any policy.

**Policies**

| Key | Name | Decision | Include | Require | Session |
|---|---|---|---|---|---|
| `block_untrusted_countries` | Block Untrusted Countries | deny | country KP | | |
| `platform_engineers_mfa` | Platform Engineers with MFA | allow | group Platform Engineers | auth method `mfa` AND login method Entra ID | 8h |
| `ci_service_token` | CI Pipeline Service Token | non_identity | service token CI Pipeline | | |

`auth_methods = ["mfa"]` means the IdP asserted MFA. Cloudflare does not prompt for a second factor itself.

**Applications**

| Key | Name | Destinations | Policies, in order | Settings |
|---|---|---|---|---|
| `grafana` | Grafana | grafana.example.com, metrics.example.com | block_untrusted_countries → platform_engineers_mfa → ci_service_token | 8h session, in launcher, `service_auth_401_redirect` |
| `pages_admin_portal` | Pages - account-a-admin | admin.example.com, account-a-admin.pages.dev, *.account-a-admin.pages.dev | block_untrusted_countries → platform_engineers_mfa | 8h session, in launcher |
| `pages_docs_site` | Pages previews - account-a-docs | *.account-a-docs.pages.dev (previews only; production is public) | block_untrusted_countries → platform_engineers_mfa | Defaults |

The bare `account-a-admin.pages.dev` hostname is listed on purpose: protecting only the custom domain would leave production reachable on pages.dev without a login, and a `*.` wildcard does not match the bare name.

### account_b

- **Organisation:** team name not set, so the existing one is adopted. Platform defaults otherwise.
- **Identity provider:** "Entra ID" (`azureAD`), `support_groups = true`, no SCIM.
- **Group:** "Staff", email domain example.net.
- **Policy:** "Staff Only", allow, include group Staff.
- **Application:** "Internal Wiki" on wiki.example.net, policy Staff Only, in launcher.
- **Not used:** deny policies, MFA requirement, service tokens.

# Part C: Related controls outside these layers

- **Device posture (`deployment/layers/device_posture/`):** platform defaults are a 5 min client schedule, 10 min integration polling, an expiration derived at twice the polling period, signed-binary checks required, and the legacy `tanium` type refused.
  - account_a rules: Cloudflare One Client running, disk encryption (Windows, macOS), OS version (Windows 11 23H2+, macOS 14.4+), firewall (Windows), CrowdStrike Falcon sensor (Windows).
  - account_b rules: Cloudflare One Client running, disk encryption (Windows, macOS, Linux).
  - **No sample Gateway or Access rule references a posture check** (`device_posture_check_ids` / `device_posture_ids` are unused). Posture is collected but not enforced.
- **Devices (`deployment/layers/devices/`):** Cloudflare One Client device settings (Gateway TCP/UDP proxy, root CA installation, override codes, emergency disconnect), the default device profile, custom profiles, split tunnels and Local Domain Fallback. Platform defaults lock the client on (`switch_locked`, no leaving the organisation, no mode switching), allow only the `warp` (Traffic and DNS) mode, prepend Cloudflare's default LAN exclusions and fallback suffixes to every managed list, and refuse a split tunnel exclusion broader than a /8 of routable space.
  - account_a: Gateway proxy on for TCP and UDP, root CA installation off (left to MDM), one-hour override codes. Default profile in exclude mode with one vendor host excluded and `corp.example.com` resolved locally; an Engineering profile without the LAN-range baseline so lab ranges go through the client; a Contractors profile in include mode for one application range.
  - account_b: none.
  - Split tunnels decide what Gateway can see: excluded traffic is never evaluated by any DNS, network or HTTP policy.
- **Pages layer:** emits `pages_access_applications`, which is copied by hand into the zerotrust account tree. The pages token has no Zero Trust scope, so the zerotrust entry is the only protection on those sites.
- **Tunnels layer:** manages cloudflared tunnels, routes and virtual networks, which private Access destinations and Gateway network rules can target.
- **Not managed anywhere in the repo** (no resource exists in any module): proxy endpoints, Cloudflare's predefined DLP profiles (referenced by UUID, not tuned), DLP datasets and sensitivity levels, Access custom pages, Access mTLS certificates, CASB. The HLD should list these as dashboard-managed, out of scope or future work.

# Known issues / open items

Flag these in the HLD; do not treat them as design intent.

1. **Tenant restriction headers are never sent.** `restrict_microsoft_365_tenants` and `restrict_google_workspace_tenants` set `settings.add_headers`, but neither the layer variable nor the module has that attribute, and Terraform drops undeclared object attributes without error. Enabling either rule would create a plain HTTP allow with no headers. For Google, that is an allow on google.com that exempts all Google traffic from every HTTP policy below it (including the download and upload blocks) and restricts nothing. Both ship `enabled = false`.
2. **Access `require` semantics are misdescribed.** The layer's `access_policies` description says "A rule set is an OR across everything named in it". Each value becomes a separate Cloudflare rule, and Cloudflare ANDs `require` rules. That is what account_a relies on (MFA AND Entra ID). But two values in one `require` field (for example two country codes) would demand both, which can never match.
3. **Placeholders that make account_a rules inert or harmful until edited:**
    - the DLP patterns in `internal_identifiers` (they match this repo's sample formats, not a real organisation's);
    - the `threat_feed_domains` list entry (example.net);
    - the DNS location networks, which must be each site's public egress range;
    - the SMTP relay address;
    - the bastion range 198.51.100.0/24, which means precedence 2030 blocks **all** outbound SSH, Telnet, SMB and RDP;
    - example.org for software sources and unmanaged storage;
    - `a-really-bad-website.net`, example.com for streaming;
    - the Microsoft and Google tenant values.
4. **`GETTING_STARTED.md` does not exist.** It is referenced from `deployment/layers/zerotrust/organization_lookup.tf` and `deployment/accounts/account_a/zerotrust.tfvars` as the place to find team-name bootstrap steps.
5. **Access sample gaps worth a design decision:** `allowed_email_domains` is empty and the dashboard is unlocked on both accounts; account_b has no deny policy and no MFA requirement; account_a's "Staff" group is unused; and no posture check is enforced anywhere (see Part C).

**Resolved on 2026-12-18** (listed in earlier drafts of this document; no longer issues):

- account_a Gateway precedence collided across builders. It now uses one band per builder (DNS 1000s, network 2000s, HTTP 3000s), and the layer and file comments describe account-wide uniqueness.
- account_a defined HTTP policies with TLS decryption unmanaged. It now sets `tls_decrypt.enabled = true` with a module-generated CA.
- account_a put a schedule on an HTTP policy. `block_streaming_during_work_hours` is now a DNS policy at 1100.
- The uninspected-HTTP guard skipped baseline HTTP policies when `gateway_settings` was null. The layer check now includes selected baseline HTTP policies, and account_b no longer selects `block_security_threats_http`.
- The Gateway layer had no `imports.tf`. It now adopts the settings singleton whenever `gateway_settings` is set, and dashboard policies listed in `gateway_policy_import_ids`.
- The `gateway_policies` description said renaming the key recreates a policy. It now says the module keys by `name`.
- The `restricted_actions` comment said `["off"]` spared the baseline. It now says the baseline bypass is refused too.
- account_a `gateway.tfvars` gave the baseline quarantine rule the wrong precedence (40). The comment now says 60.
