# Adopting Mesh nodes that already exist.
#
# WHY THIS FILE EXISTS
# A node is often created in the dashboard first, so its host can be installed
# before the pipeline runs. It is not matched by name: applied alongside it,
# this layer creates a second node of the same name, with a new ID and token
# that no host is running, and routes then point at the node nobody runs. List
# the existing ones first:
#
#   curl -s -H "Authorization: Bearer $CLOUDFLARE_API_TOKEN" \
#     "https://api.cloudflare.com/client/v4/accounts/<account_id>/warp_connector?is_deleted=false" \
#     | jq -r '.result[] | [.id, .name, .status] | @tsv'
#
# For each that matches a node in mesh_nodes, add its logical key and EXISTING
# ID to mesh_node_import_ids. The import id is "<account_id>/<node_id>".
# `import` blocks are resolved at plan time, so the saved plan the pipeline
# applies already carries the import - no `terraform import` CLI run and no
# local init. An entry is a no-op once the node is in state, and can be
# removed after the apply that adopts it.
#
# READ THE FIRST PLAN AFTER AN ADOPTION. The module always sends `ha`, and a
# different value from the node's forces replacement: a new ID and token,
# disconnecting every host running the old one. Set `ha` in mesh_nodes to what
# the node already has - check the dashboard, since a node made there may have
# it on - and approve only a plan that shows the import and no replacement. A
# different `name` is only a rename in place.
import {
  for_each = local.mesh_node_imports

  to = module.tunnel.cloudflare_zero_trust_tunnel_warp_connector.this[each.value.module_key]
  id = each.value.import_id
}
