resource "terraform_data" "preflight" {
  input = {
    rule_policies    = length(var.rule_policies)
    referenced_zones = length(local.referenced_zones)
  }

  lifecycle {
    precondition {
      condition     = length(local.dangling_zone_keys) == 0
      error_message = "zone_key does not match any entry in var.zones: ${join("; ", local.dangling_zone_keys)}. Valid keys: ${join(", ", keys(var.zones))}. Fix the key, or add the zone to zones.tfvars in the same folder as rules.tfvars."
    }

    precondition {
      condition     = length(local.empty_policies) == 0
      error_message = "These rule_policies entries configure no rules in any phase: ${join(", ", local.empty_policies)}. Give each one rules or remove it."
    }

    precondition {
      condition     = length(local.unguarded_cache_rules) == 0
      error_message = "These cache rules set cache = true without excluding authenticated traffic: ${join("; ", local.unguarded_cache_rules)}. cache = true overrides the checks that keep session-cookie responses out of the shared cache, so one signed-in user's page can be served to the next. Gate the expression on the session cookie (e.g. `and not http.cookie contains \"SESS\"`), or set acknowledge_public_response = true on the rule if the responses are the same for every visitor."
    }

    precondition {
      condition     = length(local.unacknowledged_unencrypted_origins) == 0
      error_message = "These configuration rules take encryption off the connection to the origin: ${join("; ", local.unacknowledged_unencrypted_origins)}. flexible fetches from the origin over plain HTTP; off also drops HTTPS for the visitor. If the origin serves HTTPS with any certificate, use ssl = \"full\" instead. Otherwise set acknowledge_unencrypted_origin = true on the rule."
    }
  }
}
