# Layer zerotrust - inputs.
#
#   accounts/<account>/account.tfvars     the account ID
#   accounts/<account>/zerotrust.tfvars   organization and Access settings
#   accounts/<account>/tags.tfvars        resource_tags
#   defaults.auto.tfvars                  platform defaults
#   pipeline (TF_VAR_)                    identity_provider_secrets

variable "cloudflare_account_id" {
  type        = string
  description = <<-EOT
    Cloudflare Account ID this layer run targets. Supplied from
    accounts/<account>/account.tfvars, or overridden with
    TF_VAR_cloudflare_account_id.
  EOT

  validation {
    condition     = can(regex("^[0-9a-f]{32}$", var.cloudflare_account_id))
    error_message = "cloudflare_account_id must be a 32-character hexadecimal Cloudflare account identifier."
  }
}

variable "zero_trust_team_name" {
  type        = string
  default     = null
  description = <<-EOT
    The account's Zero Trust team name - the "yourorg" in
    yourorg.cloudflareaccess.com. It is the address of every Access login page and
    the value WARP clients enrol against.

    Null adopts whatever team name the account already has, without renaming it.

    Set, it must match the account's existing team name unless
    allow_team_name_change is true: a rename breaks every Access URL and enrolled
    device, and releases the old name for anybody else to claim.

    Terraform cannot create a team name for an account that has never enabled
    Zero Trust; the plan fails with instructions.
  EOT

  validation {
    condition     = var.zero_trust_team_name == null || can(regex("^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$", coalesce(var.zero_trust_team_name, "x")))
    error_message = "zero_trust_team_name must be 1-63 characters of lower-case letters, digits and hyphens, not starting or ending with a hyphen. It becomes <name>.cloudflareaccess.com."
  }
}

variable "zero_trust_organization_name" {
  type        = string
  default     = null
  description = "Display name for the Zero Trust organization, shown on the Access login page. Defaults to the team name."
}

variable "identity_providers" {
  description = <<-EOT
    Login methods Access offers, keyed by a logical key. Rules and applications
    reference a provider by that key.

    The key is a handle and renaming it moves nothing in Cloudflare. The `name`
    is identity: changing it destroys and recreates the provider, which signs
    everybody out.

    - `name`        - Display name on the login page.
    - `type`        - "azureAD" for Microsoft Entra ID, "onetimepin" for the built-in
                      email PIN, or one of saml, oidc, google, google-apps, okta,
                      onelogin, pingone, centrify, github, facebook, linkedin,
                      yandex, cloudflare.
    - `config`      - Provider settings. For Entra ID the three that matter are
                      `client_id` and `directory_id` from the app registration, plus
                      `support_groups = true` if any rule is going to match on an
                      Entra group. `conditional_access_enabled = true` additionally
                      pulls through Conditional Access authentication contexts.
                      No client_secret field - see var.identity_provider_secrets.
    - `scim_config` - (Optional) SCIM provisioning. With `user_deprovision` and
                      `seat_deprovision`, somebody disabled in Entra loses
                      Cloudflare access without a Terraform run.

    Deleting an entry removes the login method, and anybody who could only
    authenticate that way loses access on the next apply.
  EOT
  type = map(object({
    name = string
    type = string
    config = optional(object({
      client_id                  = optional(string)
      directory_id               = optional(string)
      support_groups             = optional(bool)
      conditional_access_enabled = optional(bool)
      prompt                     = optional(string)
      claims                     = optional(list(string))
      email_claim_name           = optional(string)
      scopes                     = optional(list(string))
      auth_url                   = optional(string)
      token_url                  = optional(string)
      certs_url                  = optional(string)
      issuer_url                 = optional(string)
      sso_target_url             = optional(string)
      idp_public_certs           = optional(list(string))
      attributes                 = optional(list(string))
      email_attribute_name       = optional(string)
      sign_request               = optional(bool)
      pkce_enabled               = optional(bool)
    }), {})
    scim_config = optional(object({
      enabled                  = optional(bool)
      identity_update_behavior = optional(string)
      seat_deprovision         = optional(bool)
      user_deprovision         = optional(bool)
    }))
  }))
  default = {}

  validation {
    condition     = alltrue([for key in keys(var.identity_providers) : can(regex("^[a-z0-9_]+$", key))])
    error_message = "identity_providers keys must be lowercase alphanumeric with underscores - they become Terraform resource addresses and state keys."
  }

  validation {
    condition = length(distinct([
      for provider in var.identity_providers : lower(trimspace(provider.name))
    ])) == length(var.identity_providers)
    error_message = "Two identity_providers entries share a name. The name is the provider's identity in Cloudflare, so each must be uniquely named."
  }
}

variable "identity_provider_secrets" {
  type        = map(string)
  default     = {}
  sensitive   = true
  description = <<-EOT
    OAuth client secrets, keyed by the same key as var.identity_providers, for
    example the Entra ID app registration's client secret.

    NEVER SET FROM A FILE. The pipeline supplies it as
    TF_VAR_identity_provider_secrets, mapped in _terraform-run.yml from the
    <account>-plan environment's secrets (plan, not apply: apply runs the saved
    plan file and never re-reads TF_VAR_):

      TF_VAR_identity_provider_secrets={"entra_id":"<the secret>"}

    Account tfvars are not git-ignored, so a secret written there gets
    committed. CI's grep for credential-shaped strings is only a backstop.

    The value is stored in state in plain text, so state and saved plan files
    are credentials. To rotate, change the secret at the identity provider and
    in the environment secret, then re-apply.
  EOT
}

variable "service_tokens" {
  description = <<-EOT
    Machine credentials, keyed by a logical key. A service token is a client ID
    and secret pair a caller sends in CF-Access-Client-Id and
    CF-Access-Client-Secret headers to reach an application without a browser.

    - `name`     - Display name, and the token's identity in Cloudflare. Renaming
                   issues a new secret and breaks every caller holding the old one.
    - `duration` - (Optional) Validity, for example "8760h" for a year. Defaults to
                   var.default_service_token_duration.

    The generated secret is shown once by Cloudflare and is not an output of
    this layer. Read it from state or the dashboard when the token is first
    created, hand it to the consumer through a secret store, and rotate it by
    recreating the token.
  EOT
  type = map(object({
    name     = string
    duration = optional(string)
  }))
  default = {}

  validation {
    condition     = alltrue([for key in keys(var.service_tokens) : can(regex("^[a-z0-9_]+$", key))])
    error_message = "service_tokens keys must be lowercase alphanumeric with underscores - they become Terraform resource addresses and state keys."
  }

  validation {
    condition = length(distinct([
      for token in var.service_tokens : lower(trimspace(token.name))
    ])) == length(var.service_tokens)
    error_message = "Two service_tokens entries share a name. The name is the token's identity in Cloudflare, so each must be uniquely named."
  }
}

variable "access_groups" {
  # `any` because Terraform has no type aliases: declared here, the rule set
  # object would be written six times across this variable and access_policies.
  # `include = any` alone fails, since two groups setting different rule
  # attributes have no common map element type. modules/schema/variables.tf
  # declares the type and converts, defaults and validates every entry.
  type        = any
  default     = {}
  description = <<-EOT
    Reusable audiences, keyed by a logical key. Policies reference a group
    instead of restating its rules.

    The key is a handle. The `name` is identity: renaming it destroys and
    recreates the group.

    - `name`       - Display name in the Zero Trust dashboard.
    - `is_default` - (Optional) Attach this group to every Access application
                     created afterwards.
    - `include`    - Match any one of these and the group matches. Required.
    - `exclude`    - (Optional) Match any one of these and the group does not match,
                     whatever include said. Exclude beats include.
    - `require`    - (Optional) Conditions that must hold as well.

    A rule set is an OR across everything named in it. Leave a field out and it
    plays no part.

      everyone                - any identity that authenticated successfully
      emails                  - exact addresses
      email_domains           - everybody at a domain, for example "example.com"
      email_list_ids          - a Cloudflare list of addresses, by ID
      ip_cidrs                - source IP ranges, in CIDR form
      ip_list_ids             - a Cloudflare list of IPs, by ID
      country_codes           - two-letter ISO country codes
      group_keys              - keys from var.access_groups
      group_ids               - Access groups managed outside this layer, by ID
      service_token_keys      - keys from var.service_tokens
      service_token_ids       - service tokens managed elsewhere, by ID
      any_valid_service_token - any service token on the account
      certificate             - a valid client certificate (mTLS)
      common_names            - a client certificate carrying this CN
      auth_methods            - AMR values from the identity provider, "mfa" being the one
                                worth knowing: it means the provider asserted the user
                                completed multi-factor, not that Cloudflare prompted for it
      device_posture_ids      - WARP device posture rule IDs
      login_method_keys       - restrict to these providers, by key from
                                var.identity_providers
      login_method_ids        - the same, for a provider managed elsewhere
      entra_groups            - a Microsoft Entra ID group's object ID. Needs
                                support_groups on the provider, or Entra never sends
                                the membership and the rule silently matches nobody
      entra_auth_contexts     - an Entra Conditional Access authentication context
      saml_attributes         - a SAML attribute name and value
      oidc_claims             - an OIDC claim name and value
      external_evaluations    - delegate the decision to an external service

    The last five are lists of objects:

      entra_groups         - { group_id }
      entra_auth_contexts  - { id, ac_id }
      saml_attributes      - { attribute_name, attribute_value }
      oidc_claims          - { claim_name, claim_value }
      external_evaluations - { evaluate_url, keys_url }

    Anything taking an identity provider accepts either identity_provider_key,
    resolved against var.identity_providers, or identity_provider_id for one
    managed elsewhere. Exactly one of the two.

    group_keys is rejected here: nesting a group this layer also creates is a
    Terraform dependency cycle. Nest an externally managed group with
    group_ids, or merge the two rule sets.

    This variable is typed `any`; the exact type, defaults included, is
    var.access_groups and var.rule_sets in modules/schema/variables.tf, and so
    are the validation rules.
  EOT
}

variable "access_policies" {
  # `any` for the reason given on access_groups. The type is declared in
  # modules/schema/variables.tf.
  type        = any
  default     = {}
  description = <<-EOT
    Reusable Access policies, keyed by a logical key. A policy is a decision plus
    the rules it rests on; applications attach policies by key.

    The key is a handle. The `name` is identity: renaming destroys and recreates
    the policy.

    - `name`                           - Display name in the dashboard.
    - `decision`                       - "allow", "deny", "bypass" or "non_identity".
                                           allow        - authenticate, then evaluate the rules
                                           deny         - refuse, evaluated before allow
                                           bypass       - no authentication at all. Restricted by
                                                          default; see var.restricted_policy_decisions
                                           non_identity - match on posture, IP or a service token
                                                          with no login, which is what a machine
                                                          caller needs
    - `session_duration`               - (Optional) Overrides the organization default.
    - `isolation_required`             - (Optional) Force the session through Browser Isolation.
    - `purpose_justification_required` - (Optional) Make the user type a reason, recorded
                                         in the Access log.
    - `purpose_justification_prompt`   - (Optional) The wording of that prompt.
    - `approval_required`              - (Optional) Hold the request until somebody approves.
    - `approval_groups`                - (Optional) Who may approve, and how many are needed.
    - `include` / `exclude` / `require`

    A rule set is an OR across everything named in it. Leave a field out and it
    plays no part.

      everyone                - any identity that authenticated successfully
      emails                  - exact addresses
      email_domains           - everybody at a domain, for example "example.com"
      email_list_ids          - a Cloudflare list of addresses, by ID
      ip_cidrs                - source IP ranges, in CIDR form
      ip_list_ids             - a Cloudflare list of IPs, by ID
      country_codes           - two-letter ISO country codes
      group_keys              - keys from var.access_groups
      group_ids               - Access groups managed outside this layer, by ID
      service_token_keys      - keys from var.service_tokens
      service_token_ids       - service tokens managed elsewhere, by ID
      any_valid_service_token - any service token on the account
      certificate             - a valid client certificate (mTLS)
      common_names            - a client certificate carrying this CN
      auth_methods            - AMR values from the identity provider, "mfa" being the one
                                worth knowing: it means the provider asserted the user
                                completed multi-factor, not that Cloudflare prompted for it
      device_posture_ids      - WARP device posture rule IDs
      login_method_keys       - restrict to these providers, by key from
                                var.identity_providers
      login_method_ids        - the same, for a provider managed elsewhere
      entra_groups            - a Microsoft Entra ID group's object ID. Needs
                                support_groups on the provider, or Entra never sends
                                the membership and the rule silently matches nobody
      entra_auth_contexts     - an Entra Conditional Access authentication context
      saml_attributes         - a SAML attribute name and value
      oidc_claims             - an OIDC claim name and value
      external_evaluations    - delegate the decision to an external service

    The last five are lists of objects:

      entra_groups         - { group_id }
      entra_auth_contexts  - { id, ac_id }
      saml_attributes      - { attribute_name, attribute_value }
      oidc_claims          - { claim_name, claim_value }
      external_evaluations - { evaluate_url, keys_url }

    Anything taking an identity provider accepts either identity_provider_key,
    resolved against var.identity_providers, or identity_provider_id for one
    managed elsewhere. Exactly one of the two.

    This variable is typed `any`; the exact type, defaults included, is
    var.access_policies and var.rule_sets in modules/schema/variables.tf, and so
    are the validation rules.
  EOT
}

variable "access_applications" {
  description = <<-EOT
    The things Access protects, keyed by a logical key. An application is a
    hostname plus the ordered list of policies evaluated for every request to it.

    - `name`                        - Display name in the dashboard and the app launcher.
    - `type`                        - (Optional) "self_hosted" by default. Also ssh, vnc,
                                      rdp, warp, biso, bookmark, app_launcher, dash_sso,
                                      infrastructure, saas, mcp, mcp_portal, proxy_endpoint.
    - `domain`                      - The hostname Access sits in front of, for example
                                      "grafana.example.com". The DNS record for it must be
                                      proxied, or the request never reaches Cloudflare and
                                      Access never sees it. Managed in the zones layer, not here.
    - `extra_destinations`          - (Optional) Anything else the same application answers
                                      on, beyond `domain`. Each entry is:
                                        `type`        - "public" (default) or "private"
                                        `uri`         - public only: hostname, optionally with
                                                        a path, wildcards allowed
                                        `hostname`    - private only: an SNI served by the
                                                        origin, reached over WARP
                                        `cidr`        - private only: an IP range. A single
                                                        address needs /32
                                        `l4_protocol` - private only: "tcp" or "udp"
                                        `port_range`  - private only: a port or a range
                                        `vnet_id`     - private only: one virtual network
                                      `domain` is added to the list automatically, so do not
                                      restate it here. See the note at the end.
    - `policy_keys`                 - Keys from var.access_policies, IN EVALUATION ORDER.
                                      The first match decides, so put deny policies first.
    - `policy_ids`                  - (Optional) Policies managed elsewhere, appended after.
    - `allowed_idp_keys`            - (Optional) Restrict the login page to these providers.
                                      Empty offers every provider on the account. This cannot
                                      name a provider created in the same run - see the note
                                      at the end.
    - `allowed_idp_ids`             - (Optional) The same, by ID.
    - `session_duration`            - (Optional) Overrides the organization default.
    - `auto_redirect_to_identity`   - (Optional) Skip the provider chooser. Only sensible with
                                      exactly one allowed provider.
    - `app_launcher_visible`        - (Optional) Show a tile in the Access launcher.
    - `enable_binding_cookie`       - (Optional) Bind the session cookie to the client, which
                                      stops it being replayed from another machine.
    - `http_only_cookie_attribute`  - (Optional) Keep the session cookie away from JavaScript.
                                      Leave it on unless a front end genuinely has to read it.
    - `same_site_cookie_attribute`  - (Optional) "none", "lax" or "strict".
    - `path_cookie_attribute`       - (Optional) Scope the cookie to the application's path.
    - `custom_deny_message`         - (Optional) What somebody refused is told.
    - `custom_deny_url`             - (Optional) Where they are sent instead.
    - `skip_interstitial`           - (Optional) Drop the redirect notice. Useful for APIs.
    - `service_auth_401_redirect`   - (Optional) Answer 401 rather than serving a login page.
                                      Turn it on for anything a machine calls.
    - `options_preflight_bypass`    - (Optional) Let CORS preflights through unauthenticated.
    - `allow_authenticate_via_warp` - (Optional) Accept WARP device identity instead of a
                                      browser login.
    - `tags`                        - (Optional) Access tags, for grouping in the dashboard.
    - `cors_headers`                - (Optional) CORS handling for a browser-called API.

    allowed_idp_keys cannot name a provider that does not exist yet. Cloudflare
    models the field as a set, and a set holding an ID that is only known after
    apply is unknown in its entirety, which the provider refuses at plan time.
    Apply the provider first and the application after, or express the
    restriction as login_method_keys in a policy, which is enforced rather than
    merely displayed and copes with an ID that is not known yet.

    Cloudflare's `destinations` is the COMPLETE set of what Access secures for an
    application; `domain` is only the primary hostname shown in the App Launcher.
    The layer prepends `domain` to the destinations, since an application whose
    destinations omit its own hostname looks protected in the dashboard and is not.
  EOT
  type = map(object({
    name   = string
    type   = optional(string, "self_hosted")
    domain = optional(string)
    extra_destinations = optional(list(object({
      type        = optional(string, "public")
      uri         = optional(string)
      hostname    = optional(string)
      cidr        = optional(string)
      l4_protocol = optional(string)
      port_range  = optional(string)
      vnet_id     = optional(string)
    })), [])
    policy_keys                 = optional(list(string), [])
    policy_ids                  = optional(list(string), [])
    allowed_idp_keys            = optional(list(string), [])
    allowed_idp_ids             = optional(list(string), [])
    session_duration            = optional(string)
    auto_redirect_to_identity   = optional(bool)
    app_launcher_visible        = optional(bool)
    enable_binding_cookie       = optional(bool)
    http_only_cookie_attribute  = optional(bool)
    same_site_cookie_attribute  = optional(string)
    path_cookie_attribute       = optional(bool)
    custom_deny_message         = optional(string)
    custom_deny_url             = optional(string)
    skip_interstitial           = optional(bool)
    service_auth_401_redirect   = optional(bool)
    options_preflight_bypass    = optional(bool)
    allow_authenticate_via_warp = optional(bool)
    tags                        = optional(list(string), [])
    cors_headers = optional(object({
      allow_all_headers = optional(bool)
      allow_all_methods = optional(bool)
      allow_all_origins = optional(bool)
      allow_credentials = optional(bool)
      allowed_headers   = optional(list(string))
      allowed_methods   = optional(list(string))
      allowed_origins   = optional(list(string))
      max_age           = optional(number)
    }))
  }))
  default = {}

  validation {
    condition     = alltrue([for key in keys(var.access_applications) : can(regex("^[a-z0-9_]+$", key))])
    error_message = "access_applications keys must be lowercase alphanumeric with underscores - they become Terraform resource addresses and state keys."
  }

  validation {
    condition = length(distinct([
      for application in var.access_applications : lower(trimspace(application.name))
    ])) == length(var.access_applications)
    error_message = "Two access_applications entries share a name. Each application must be uniquely named."
  }

  validation {
    condition = alltrue([
      for application in var.access_applications : length(application.policy_keys) + length(application.policy_ids) > 0
    ])
    error_message = "Each access_applications entry must attach at least one policy through policy_keys or policy_ids; with none, it admits nobody."
  }
}

# Platform defaults (defaults.auto.tfvars)
variable "default_session_duration" {
  type        = string
  default     = "24h"
  description = <<-EOT
    How long an Access session lasts before the user authenticates again, for any
    application and policy that sets none of its own. Applied to the Zero Trust
    organization.
  EOT

  validation {
    condition     = can(regex("^([0-9]+(ns|us|ms|s|m|h))+$", var.default_session_duration))
    error_message = "default_session_duration must be a Go duration such as \"24h\" or \"2h45m\"."
  }
}

variable "default_warp_auth_session_duration" {
  type        = string
  default     = "24h"
  description = "How long a WARP authentication session lasts before the device re-authenticates."

  validation {
    condition     = can(regex("^([0-9]+(ns|us|ms|s|m|h))+$", var.default_warp_auth_session_duration))
    error_message = "default_warp_auth_session_duration must be a Go duration such as \"24h\"."
  }
}

variable "default_service_token_duration" {
  type        = string
  default     = "8760h"
  description = <<-EOT
    Validity given to a service token that names no duration of its own. A year
    by default. Cloudflare also accepts "forever", for a token that never expires.
  EOT

  validation {
    condition     = var.default_service_token_duration == "forever" || can(regex("^([0-9]+(ns|us|ms|s|m|h))+$", var.default_service_token_duration))
    error_message = "default_service_token_duration must be a Go duration such as \"8760h\", or the literal \"forever\"."
  }
}

variable "user_seat_expiration_inactive_time" {
  type        = string
  default     = "730h"
  description = "How long a Zero Trust seat survives with no login before Cloudflare releases it. Cloudflare's minimum is 730h, about a month."

  validation {
    condition     = can(regex("^([0-9]+(ns|us|ms|s|m|h))+$", var.user_seat_expiration_inactive_time))
    error_message = "user_seat_expiration_inactive_time must be a Go duration such as \"730h\". Cloudflare's minimum is 730h."
  }
}

variable "lock_dashboard_to_read_only" {
  type        = bool
  default     = false
  description = <<-EOT
    Lock every Zero Trust setting in the Cloudflare dashboard to read-only, for
    everybody, whatever role they hold, so this repository is the only route to
    an Access change.

    Turn it on once the account is steady; an account still being built needs
    the dashboard. When lifting it, record why in ui_read_only_toggle_reason.
  EOT
}

variable "ui_read_only_toggle_reason" {
  type        = string
  default     = null
  description = "The reason recorded by Cloudflare when lock_dashboard_to_read_only is lifted. Set it in the same pull request that lifts the lock, so the audit trail says why."
}

variable "auto_redirect_to_identity" {
  type        = bool
  default     = false
  description = "Skip the identity provider chooser and send users straight to the provider. Only for accounts with a single login method; with more, the others become unreachable."
}

variable "allow_authenticate_via_warp" {
  type        = bool
  default     = false
  description = "Let a WARP-enrolled device satisfy authentication for any application, without a browser login. Device enrolment then becomes what protects the application, so turn it on only where enrolment is itself controlled."
}

variable "login_design" {
  type = object({
    background_color = optional(string)
    footer_text      = optional(string)
    header_text      = optional(string)
    logo_path        = optional(string)
    text_color       = optional(string)
  })
  default     = null
  description = <<-EOT
    Branding for the Access login page: colours, header and footer text, and a
    logo URL.
  EOT
}

variable "restricted_policy_decisions" {
  type        = list(string)
  default     = ["bypass"]
  description = <<-EOT
    Policy decisions this layer refuses to create. The plan fails naming the
    policy and the decision.

    "bypass" is restricted by default because it removes authentication from
    every application the policy is attached to. Allow it by removing it from
    this list.

    Emptying the list disables the check.
  EOT
}

variable "allowed_email_domains" {
  type        = list(string)
  default     = []
  description = <<-EOT
    Email domains an Access rule may admit, for example ["example.com"]. Matched
    case-insensitively against email_domains entries and against the part after
    the "@" in emails entries. Empty, the default, allows any domain.
  EOT

  validation {
    condition     = alltrue([for domain in var.allowed_email_domains : can(regex("^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\\.)+[a-z]{2,}$", lower(trimspace(domain))))])
    error_message = "Each allowed_email_domains entry must be a bare domain such as example.com - no \"@\", no scheme, no path."
  }
}

variable "allow_team_name_change" {
  type        = bool
  default     = false
  description = <<-EOT
    Permit zero_trust_team_name to differ from the team name the account already
    has, which renames the team domain.

    A rename changes every Access application URL, forces every WARP device to
    re-enrol, and releases the old name for anybody else to register. To rename
    deliberately, set this true, apply, and set it back.
  EOT
}

# Resource tags (accounts/<account>/tags.tfvars)
variable "resource_tags" {
  description = <<-EOT
    Cloudflare resource tags. The same file reaches every layer that tags - zones,
    zerotrust, r2, workers and d1 - and each reads `defaults`, `allowed_values`
    and its own section, ignoring the rest.

    - `defaults`       - (Optional) Tags for every resource of every type.
    - `allowed_values` - (Optional) Tag key => the only values it may take, so
                         "prod" and "production" cannot split one filter.
    - `zones`, `access_applications`, `r2_buckets`, `kv_namespaces`,
      `d1_databases`, `queues`, `worker_scripts`
                       - (Optional) One per resource type, each with:
                           `defaults`  - tags for every resource of the type
                           `resources` - logical key => tags for one resource,
                                         keyed as in that type's own tfvars

    Later wins: defaults, then <type>.defaults, then <type>.resources[key]. A
    null value drops a key an earlier level set. `managed-by` and `layer` are
    set by the layer itself and rejected here.

    Nothing in Terraform calls the Tagging API - the provider has no resource
    for it. tags.tf resolves each resource's set and outputs it as
    `resource_tags`, and .github/scripts/resource-tags.sh applies it after the
    apply.

    Not to be confused with `access_applications[*].tags`, which are Access
    tags - dashboard grouping inside Zero Trust, a separate feature.
  EOT
  type = object({
    defaults       = optional(map(string), {})
    allowed_values = optional(map(list(string)), {})
    zones = optional(object({
      defaults  = optional(map(string), {})
      resources = optional(map(map(string)), {})
    }), {})
    access_applications = optional(object({
      defaults  = optional(map(string), {})
      resources = optional(map(map(string)), {})
    }), {})
    r2_buckets = optional(object({
      defaults  = optional(map(string), {})
      resources = optional(map(map(string)), {})
    }), {})
    kv_namespaces = optional(object({
      defaults  = optional(map(string), {})
      resources = optional(map(map(string)), {})
    }), {})
    d1_databases = optional(object({
      defaults  = optional(map(string), {})
      resources = optional(map(map(string)), {})
    }), {})
    queues = optional(object({
      defaults  = optional(map(string), {})
      resources = optional(map(map(string)), {})
    }), {})
    worker_scripts = optional(object({
      defaults  = optional(map(string), {})
      resources = optional(map(map(string)), {})
    }), {})
  })
  default = {}
}
