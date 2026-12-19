# Cross-variable checks, on a state-only resource from Terraform's built-in
# provider because a module block cannot carry lifecycle.precondition. No
# credentials, no API calls.
#
# This layer resolves nothing through the API, so every condition here is decided
# from variables alone and fires in CI's offline plan.

resource "terraform_data" "preflight" {
  input = {
    bulk_redirect_lists = length(var.bulk_redirect_lists)
    bulk_redirect_rules = length(var.bulk_redirect_rules)
    zones               = length(var.zones)
  }

  lifecycle {
    precondition {
      condition     = length(local.dangling_list_keys) == 0
      error_message = "A rule references a list this layer does not declare: ${join("; ", local.dangling_list_keys)}. Valid keys: ${join(", ", keys(var.bulk_redirect_lists))}."
    }

    precondition {
      condition     = length(local.dangling_scope_zone_keys) == 0
      error_message = "A rule scope references a zone key that is not in var.zones: ${join("; ", local.dangling_scope_zone_keys)}. Valid keys: ${join(", ", keys(var.zones))}. Fix the key, or add the zone to zones.tfvars in the same folder as bulk_redirects.tfvars."
    }

    precondition {
      condition     = length(local.unreferenced_lists) == 0
      error_message = "These lists have no rule referencing them: ${join("; ", local.unreferenced_lists)}. A list with no rule counts against the account's list quota and redirects nothing. Add a bulk_redirect_rules entry (enabled = false to stage or roll back), or set allow_unreferenced_lists = true in layers/bulk_redirects/defaults.auto.tfvars."
    }

    precondition {
      condition     = length(local.hostnames_outside_inventory) == 0
      error_message = "These hostnames sit in no zone in var.zones: ${join(", ", local.hostnames_outside_inventory)}. Cloudflare accepts a redirect on a hostname the account does not serve, but it never matches. Add the zone to zones.tfvars, fix the hostname, or set allow_hostnames_outside_zone_inventory = true where the zone is managed elsewhere."
    }

    precondition {
      condition     = length(local.items_without_manage_items) == 0
      error_message = "These lists supply rows but do not set manage_items: ${join("; ", local.items_without_manage_items)}. The rows would be silently ignored. Set manage_items = true to have Terraform own them (it then replaces the whole list on every apply), or remove them and load the list through the Lists API."
    }

    precondition {
      condition     = length(local.oversized_lists) == 0
      error_message = "These lists declare more rows than Terraform should own: ${join("; ", local.oversized_lists)}. Cloudflare replaces the entire list on every write, so each row is in state and in every plan. Set manage_items = false and load the rows with a PUT to /accounts/<account>/rules/lists/<list_id>/items against the list_id this layer outputs, or raise max_managed_items on the list."
    }

    precondition {
      condition     = length(var.bulk_redirect_lists) <= var.max_bulk_redirect_lists
      error_message = "This account declares ${length(var.bulk_redirect_lists)} Bulk Redirect Lists, over the max_bulk_redirect_lists ceiling of ${var.max_bulk_redirect_lists}. Cloudflare enforces the quota at apply time, so an over-quota apply fails partway and leaves the layer half-applied. Ask the account team to raise the quota before raising max_bulk_redirect_lists."
    }

    precondition {
      condition     = length(var.bulk_redirect_rules) <= var.max_bulk_redirect_rules
      error_message = "This account declares ${length(var.bulk_redirect_rules)} Bulk Redirect rules, over the max_bulk_redirect_rules ceiling of ${var.max_bulk_redirect_rules}. Cloudflare enforces the quota at apply time. Ask the account team to raise the quota before raising max_bulk_redirect_rules."
    }
  }
}
