# Adopts D1 databases that already exist under a declared name.
#
# A D1 database name is unique within an account, so creating one that already
# exists is refused at apply. Every declared name is looked up and a match is
# imported instead of created; once a database is in state its import is a
# no-op. The import ID, "<account_id>/<database_uuid>", is built from the lookup.
#
# READ THE FIRST PLAN AFTER AN ADOPTION. It reconciles the database against
# d1.tfvars:
#   - jurisdiction. Replace-on-change, so a mismatch fails preflight rather than
#     planning the destroy. Fix d1.tfvars to match what exists.
#   - primary_location_hint. Ignored after creation by the module, so a hint in
#     d1.tfvars never replaces an adopted database.
#   - read_replication_mode. Changes in place; turning replication off takes up
#     to 24 hours. Left unset, the plan shows the imported mode going to null:
#     set it to the mode the database already has to keep the adoption plan to
#     the import alone.

data "cloudflare_d1_databases" "this" {
  for_each = var.d1_databases

  account_id = var.cloudflare_account_id
  name       = each.value.name
}

import {
  for_each = {
    for key, found in local.existing_d1_databases : key => (found.uuid != null ? found.uuid : found.id)
    if found != null
  }

  to = module.d1_databases[each.key].cloudflare_d1_database.this
  id = "${var.cloudflare_account_id}/${each.value}"
}
