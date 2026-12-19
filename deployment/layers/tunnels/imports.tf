# Adopts Mesh nodes that already exist, such as one created in the dashboard so
# its host could be installed first. Nodes are not matched by name: without an
# import this layer creates a second node of the same name, with a new ID and
# token that no host runs. List the existing ones:
#
#   curl -s -H "Authorization: Bearer $CLOUDFLARE_API_TOKEN" \
#     "https://api.cloudflare.com/client/v4/accounts/<account_id>/warp_connector?is_deleted=false" \
#     | jq -r '.result[] | [.id, .name, .status] | @tsv'
#
# Add each match to mesh_node_import_ids as logical key => existing ID. Imports
# resolve at plan time, so the pipeline's saved plan carries them; no CLI
# `terraform import` is needed. An entry is a no-op once the node is in state,
# and can be removed after the apply that adopts it.
#
# READ THE FIRST PLAN AFTER AN ADOPTION. The module always sends `ha`, and a
# value different from the node's forces replacement: a new ID and token,
# disconnecting every host running the old one. Set `ha` in mesh_nodes to the
# node's current value (check the dashboard) and approve only a plan that
# shows the import and no replacement. A different `name` is a rename in place.
import {
  for_each = local.mesh_node_imports

  to = module.tunnel.cloudflare_zero_trust_tunnel_warp_connector.this[each.value.module_key]
  id = each.value.import_id
}
