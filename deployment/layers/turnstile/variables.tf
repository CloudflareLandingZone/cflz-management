# Layer turnstile - inputs.
#
# Cloudflare Turnstile widgets. Account-scoped and attached to no zone.
#
# Config files, read from the folder the layer runs in: accounts/<account>/ or
# an environment folder inside it. account.tfvars always comes from the account
# folder.
#   account.tfvars   - the account ID, shared with every layer
#   turnstile.tfvars - the widgets, consumed only here

variable "cloudflare_account_id" {
  type        = string
  description = "Cloudflare Account ID this layer run targets. Supplied from accounts/<account>/account.tfvars. Widgets are account-scoped, and a widget's sitekey is only valid for the account that issued it."

  validation {
    condition     = can(regex("^[0-9a-f]{32}$", var.cloudflare_account_id))
    error_message = "cloudflare_account_id must be a 32-character hexadecimal Cloudflare account identifier."
  }
}

variable "turnstile_widgets" {
  description = <<-EOT
    Turnstile widgets, keyed by a logical key. The key is part of the state
    address: renaming one recreates the widget with a new sitekey.

    - `name`            - Label shown in the Cloudflare dashboard. Must be unique
                          within this file.
    - `domains`         - Hostnames the widget may run on. A hostname covers itself
                          and every subdomain, so "example.com" also serves
                          "www.example.com"; listing "www.example.com" does NOT serve
                          the apex. FQDNs only - no scheme, port, path or wildcard.
    - `mode`            - (Optional) managed | non-interactive | invisible. Falls back
                          to var.default_widget_mode.
    - `bot_fight_mode`  - (Optional, default false) Enterprise. Serves deliberately
                          expensive challenges to clients judged malicious.
    - `clearance_level` - (Optional) Pre-clearance. The widget issues a cf_clearance
                          cookie satisfying WAF challenges on the matching zone:
                          no_clearance | jschallenge | managed | interactive. Only
                          meaningful when the hostname is a zone on this account that
                          is proxied through Cloudflare.
    - `ephemeral_id`    - (Optional, default false) Enterprise. Returns an ephemeral ID
                          in the /siteverify response, for spotting a single client
                          solving repeatedly.
    - `offlabel`        - (Optional, default false) Enterprise. Removes Cloudflare
                          branding. Gated by var.allow_offlabel_widgets.
    - `region`          - (Optional) world | china. Falls back to
                          var.default_widget_region. FIXED AT CREATION: changing it
                          replaces the widget and issues a new sitekey.

    A REPLACEMENT IS AN OUTAGE
    In-place updates (hostnames, mode, branding) keep the sitekey. A replacement
    or key rename issues a new one, and every challenge on pages still carrying
    the old sitekey fails until they are redeployed. Check plans on this layer
    for "must be replaced" before approving.
  EOT

  type = map(object({
    name            = string
    domains         = list(string)
    mode            = optional(string)
    bot_fight_mode  = optional(bool, false)
    clearance_level = optional(string)
    ephemeral_id    = optional(bool, false)
    offlabel        = optional(bool, false)
    region          = optional(string)
  }))
  default = {}

  validation {
    condition     = alltrue([for key in keys(var.turnstile_widgets) : can(regex("^[a-z0-9_]+$", key))])
    error_message = "turnstile_widgets keys must be lowercase alphanumeric with underscores. The key is a state address - renaming one recreates the widget with a new sitekey."
  }
}

variable "turnstile_widget_import_ids" {
  description = <<-EOT
    Widgets that already exist at Cloudflare, to adopt into state rather than
    create: a key from turnstile_widgets => that widget's existing sitekey. See
    imports.tf.

    Set in the turnstile.tfvars that declares the widget. An entry is a no-op
    once the widget is in state, and can be removed after the apply that adopts it.
  EOT
  type        = map(string)
  default     = {}

  validation {
    condition     = alltrue([for key in keys(var.turnstile_widget_import_ids) : contains(keys(var.turnstile_widgets), key)])
    error_message = "Every turnstile_widget_import_ids key must match an entry in turnstile_widgets. That entry's settings are what the adopted widget is then held to."
  }

  validation {
    condition     = alltrue([for sitekey in values(var.turnstile_widget_import_ids) : startswith(trimspace(sitekey), "0x")])
    error_message = "turnstile_widget_import_ids values must be existing sitekeys (they start with 0x), from GET /accounts/<account_id>/challenges/widgets."
  }
}

variable "default_widget_mode" {
  type        = string
  description = "Mode for a widget that does not state one. Set in defaults.auto.tfvars."

  validation {
    condition     = contains(["managed", "non-interactive", "invisible"], var.default_widget_mode)
    error_message = "default_widget_mode must be one of: managed, non-interactive, invisible."
  }
}

variable "default_widget_region" {
  type        = string
  description = "Region for a widget that does not state one. Set in defaults.auto.tfvars. Immutable per widget once created."

  validation {
    condition     = contains(["world", "china"], var.default_widget_region)
    error_message = "default_widget_region must be world or china."
  }
}

variable "max_domains_per_widget" {
  type        = number
  description = "Ceiling on hostnames in a single widget, enforced before the API sees it. Set in defaults.auto.tfvars."

  validation {
    condition     = var.max_domains_per_widget > 0 && var.max_domains_per_widget <= 200
    error_message = "max_domains_per_widget must be between 1 and 200 - 200 is Cloudflare's Enterprise ceiling, 10 on every other plan."
  }
}

variable "allow_offlabel_widgets" {
  type        = bool
  description = "Whether a widget may set offlabel = true, removing Cloudflare branding. Set in defaults.auto.tfvars."
}

variable "invisible_mode_privacy_addendum_accepted" {
  type        = bool
  description = "Whether the account has accepted Cloudflare's privacy addendum, which invisible mode requires. Set in defaults.auto.tfvars."
}
