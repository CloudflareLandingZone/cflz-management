# Cross-variable checks, on a state-only resource from Terraform's built-in
# provider because a module block cannot carry lifecycle.precondition. No
# credentials, no API calls.
#
# Every condition here reads var.*, local.worker_baseline or a data source,
# never the resolved local.worker_scripts: that one carries module outputs,
# which are unknown until apply, and a precondition on an unknown value is
# deferred to apply - which is after the operator has stopped looking at the
# plan. Data sources are read at plan time, so the D1 lookup is safe to assert
# on.

resource "terraform_data" "preflight" {
  input = {
    kv_namespaces    = length(var.kv_namespaces)
    d1_databases     = length(var.d1_databases)
    queues           = length(var.queues)
    worker_scripts   = length(var.worker_scripts)
    referenced_zones = length(local.referenced_zones)
  }

  lifecycle {
    precondition {
      condition     = length(local.dangling_zone_keys) == 0
      error_message = "zone_key does not match any entry in var.zones: ${join("; ", local.dangling_zone_keys)}. Valid keys: ${join(", ", keys(var.zones))}. Fix the key, or add the zone to zones.tfvars in the same folder as workers.tfvars."
    }

    precondition {
      condition     = length(local.dangling_kv_namespace_keys) == 0
      error_message = "A binding references a KV namespace that this layer does not declare: ${join("; ", local.dangling_kv_namespace_keys)}. Valid keys: ${join(", ", keys(var.kv_namespaces))}. A namespace created elsewhere can still be bound - pass its namespace_id directly instead."
    }

    precondition {
      condition     = length(local.dangling_worker_keys) == 0
      error_message = "A service binding references a Worker that this layer does not declare: ${join("; ", local.dangling_worker_keys)}. Valid keys: ${join(", ", keys(var.worker_scripts))}. For a Worker owned elsewhere, set service to its name instead of worker_key."
    }

    precondition {
      condition     = length(local.dangling_d1_database_keys) == 0
      error_message = "A binding references a D1 database that is not in var.d1_databases: ${join("; ", local.dangling_d1_database_keys)}. Valid keys: ${join(", ", keys(var.d1_databases))}. Declare it in d1.tfvars in the same folder as workers.tfvars; that file must assign only d1_databases, or it does not reach this layer. For a database created outside the d1 layer, pass its database_id instead."
    }

    precondition {
      condition     = length(local.unresolved_d1_databases) == 0
      error_message = "These D1 databases are bound by a Worker but do not exist at Cloudflare yet: ${join("; ", local.unresolved_d1_databases)}. Apply the d1 layer for this folder first. A hand-dispatched plan of every layer shows this for any database added in the same change."
    }

    precondition {
      condition     = length(local.dangling_queue_keys) == 0
      error_message = "A binding references a queue that this layer does not declare: ${join("; ", local.dangling_queue_keys)}. Valid keys: ${join(", ", keys(var.queues))}. A queue owned elsewhere can still be produced to - pass its queue_name directly instead."
    }

    precondition {
      condition     = length(local.dangling_queue_consumer_worker_keys) == 0
      error_message = "A queue consumer references a Worker that this layer does not declare: ${join("; ", local.dangling_queue_consumer_worker_keys)}. Valid keys: ${join(", ", keys(var.worker_scripts))}. For a Worker deployed elsewhere, set script_name to its name instead of worker_key."
    }

    precondition {
      condition     = length(local.dangling_dead_letter_queue_keys) == 0
      error_message = "A queue consumer's dead letter queue names a queue this layer does not declare: ${join("; ", local.dangling_dead_letter_queue_keys)}. Valid keys: ${join(", ", keys(var.queues))}. For a queue owned elsewhere, set dead_letter_queue to its name instead."
    }

    precondition {
      condition     = length(local.self_dead_letter_queues) == 0
      error_message = "These queues are their own dead letter queue: ${join("; ", local.self_dead_letter_queues)}. Failed messages would loop back into the same queue and never drain. Point it at a separate queue."
    }

    precondition {
      condition     = length(local.queues_without_consumer) == 0
      error_message = "These queues have nothing reading them: ${join("; ", local.queues_without_consumer)}. Their messages expire silently at the retention period. Declare a consumer, or set allow_queues_without_consumer = true in layers/workers/defaults.auto.tfvars if the consumer lives outside this pipeline. Queues used as a dead letter queue are exempt."
    }

    precondition {
      condition     = length(local.consumers_without_dead_letter_queue) == 0
      error_message = "These queue consumers have no dead letter queue: ${join("; ", local.consumers_without_dead_letter_queue)}. A message that fails max_retries times is deleted without a copy. Add dead_letter_queue_key pointing at another entry in var.queues, or set allow_queue_consumer_without_dead_letter_queue = true if the messages are disposable."
    }

    precondition {
      condition     = length(local.missing_script_files) == 0
      error_message = "These Worker source files do not exist in layers/workers/: ${join("; ", local.missing_script_files)}. The path is relative to var.worker_source_dir in this layer, not to the account tree."
    }

    precondition {
      condition     = length(local.missing_kv_pairs_files) == 0
      error_message = "These KV data files do not exist in layers/workers/: ${join("; ", local.missing_kv_pairs_files)}. The path is relative to var.kv_data_dir."
    }

    precondition {
      condition     = length(local.duplicate_kv_file_keys) == 0
      error_message = "A KV data file repeats a key: ${join("; ", local.duplicate_kv_file_keys)}. Cloudflare accepts it and the last value silently wins. Remove the duplicates."
    }

    precondition {
      condition     = length(local.oversized_kv_namespaces) == 0
      error_message = "These namespaces declare more pairs than Terraform should own: ${join("; ", local.oversized_kv_namespaces)}. Load a dataset this size from the pipeline with `wrangler kv bulk put --namespace-id <id> <file.json> --remote` against the namespace_id this layer outputs and leave `pairs` empty, or raise max_managed_pairs on the namespace."
    }

    precondition {
      condition     = length(local.duplicate_route_patterns) == 0
      error_message = "Two Workers claim the same route pattern: ${join(", ", local.duplicate_route_patterns)}. Cloudflare keeps one route per pattern, so the last Worker applied would win."
    }

    precondition {
      condition     = length(local.duplicate_custom_domain_hostnames) == 0
      error_message = "Two Workers claim the same custom domain hostname: ${join(", ", local.duplicate_custom_domain_hostnames)}. A hostname serves one Worker."
    }

    precondition {
      condition     = length(local.hostnames_claimed_by_route_and_domain) == 0
      error_message = "A route and a custom domain claim the same hostname: ${join("; ", local.hostnames_claimed_by_route_and_domain)}. The custom domain takes the whole hostname, so the route never fires."
    }

    precondition {
      condition     = length(local.route_hosts_outside_zone) == 0
      error_message = "A route pattern's hostname is not inside the zone it references: ${join("; ", local.route_hosts_outside_zone)}. Cloudflare would reject it only after creating the Worker, leaving the layer half-applied."
    }

    precondition {
      condition     = length(local.hostnames_outside_zone) == 0
      error_message = "A custom domain hostname is not inside the zone it references: ${join("; ", local.hostnames_outside_zone)}. Cloudflare would reject it only after creating the Worker, leaving the layer half-applied."
    }

    precondition {
      condition     = length(local.inline_secret_bindings) == 0
      error_message = "These bindings carry a secret as a literal value: ${join("; ", local.inline_secret_bindings)}. A secret_text binding puts the secret in the variable file, the plan output and Terraform state. Use a secrets_store_secret binding (store_id and secret_name) instead, or set allow_inline_secret_text = true in layers/workers/defaults.auto.tfvars."
    }

    precondition {
      condition     = length(local.unpinned_compatibility_dates) == 0
      error_message = "These Workers have no compatibility_date: ${join("; ", local.unpinned_compatibility_dates)}. Without one, Cloudflare pins the runtime to the upload date, so redeploying unchanged code can change behaviour. Set default_compatibility_date in layers/workers/defaults.auto.tfvars, or a per-Worker date, or set allow_unpinned_compatibility_date = true."
    }

    precondition {
      condition     = length(local.observability_disabled) == 0
      error_message = "These Workers have Workers Logs switched off: ${join("; ", local.observability_disabled)}. Logs cannot be recovered for requests already served. To reduce volume, set observability.head_sampling_rate instead, or set allow_disabled_observability = true in layers/workers/defaults.auto.tfvars."
    }

    # Tags are written after the apply by a job that only sees the output, so a
    # bad key would otherwise surface there - after this plan was approved.
    precondition {
      condition     = length(local.resource_tag_problems) == 0
      error_message = "resource_tags in tags.tfvars: ${join("; ", local.resource_tag_problems)}."
    }
  }
}
