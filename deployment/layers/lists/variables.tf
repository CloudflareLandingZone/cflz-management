# Account-scoped Cloudflare Lists: the named containers that rule expressions
# refer to as `$name`. IP blocklists, corporate egress ranges, partner address
# ranges.
#
# Applies in the same tier as `zones`, one before `waf`, so a list and the waf
# rule that references it can land in the same pull request.
#
# Bulk Redirect Lists are NOT here. They have their own row schema and their own
# ruleset phase, and live in the bulk_redirects layer.
#
# Config files, read from the folder the layer runs in: accounts/<account>/ or
# an environment folder inside it. account.tfvars always comes from the account
# folder. Lists are account-scoped and named, so the same name cannot be
# declared in two folders of one account.
#   account.tfvars - the account ID, shared with every layer
#   lists.tfvars   - the lists, consumed only here

variable "cloudflare_account_id" {
  type        = string
  description = "Cloudflare Account ID this layer run targets. Lists are account-scoped: one list is visible to every zone in the account."

  validation {
    condition     = can(regex("^[0-9a-f]{32}$", var.cloudflare_account_id))
    error_message = "cloudflare_account_id must be a 32-character hexadecimal Cloudflare account identifier."
  }
}

variable "account_lists" {
  description = <<-EOT
    Account-scoped lists, keyed by a logical key. The key is Terraform's handle;
    `name` is what Cloudflare and every rule expression see.

    - `name`              - The list name, as `$name` in a rule expression. Lowercase
                            letters, numbers and underscores only, to 50 characters.
                            Renaming one makes every rule that reads it silently
                            match nothing.
    - `kind`              - ip | asn | hostname. Fixed at creation: changing it destroys
                            and recreates the list, and every rule referring to it
                            matches nothing until the new one exists.
    - `description`       - (Optional) Free text, shown in the dashboard.
    - `manage_items`      - (Optional, default false) Whether Terraform owns the rows.
    - `items`             - (Optional) The rows, used only when manage_items is true.
    - `max_managed_items` - (Optional, default 200) Ceiling on Terraform-owned rows.

    WHO OWNS THE CONTENTS
    manage_items = false: Terraform creates the container and never reads or
    writes its rows. Rows added through the dashboard or API take effect
    immediately and survive later applies. Use it for operationally maintained
    blocklists.

    manage_items = true: every apply overwrites the whole list, deleting rows
    added out of band. Use it for small, stable lists such as corporate egress
    ranges or a payment provider's published address ranges.
  EOT

  type = map(object({
    name              = string
    kind              = optional(string, "ip")
    description       = optional(string)
    manage_items      = optional(bool, false)
    max_managed_items = optional(number, 200)
    items = optional(list(object({
      ip      = optional(string)
      asn     = optional(number)
      comment = optional(string)
      hostname = optional(object({
        url_hostname           = string
        exclude_exact_hostname = optional(bool)
      }))
    })), [])
  }))
  default = {}

  validation {
    condition     = alltrue([for key in keys(var.account_lists) : can(regex("^[a-z0-9_]+$", key))])
    error_message = "account_lists keys must be lowercase alphanumeric with underscores."
  }

  validation {
    condition     = length(distinct([for l in var.account_lists : lower(l.name)])) == length(var.account_lists)
    error_message = "Two account_lists entries share a `name`; list names must be unique within an account."
  }
}
