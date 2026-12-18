# Adopting Pages projects that already exist.
#
# WHY THIS FILE EXISTS
# Projects are usually created in the dashboard long before anyone writes them
# down. A project name is unique per account, so the first apply of this layer
# against an existing one does not create a duplicate - it fails, after the
# plan was approved. List what is there first:
#
#   curl -s -H "Authorization: Bearer $CLOUDFLARE_API_TOKEN" \
#     "https://api.cloudflare.com/client/v4/accounts/<account_id>/pages/projects" \
#     | jq -r '.result[] | [.name, .subdomain, (.domains | join(","))] | @tsv'
#
# For each project that matches one in pages.tfvars, add its logical key to
# pages_project_import_keys; for each of its custom domains that already exists,
# add the hostname under that key in pages_domain_import_hostnames. Both go in
# that account's pages.tfvars, never in this file: every account runs this same
# code, so a project written here would be imported in every account. The
# project import id is "<account_id>/<project_name>" and the domain one is
# "<account_id>/<project_name>/<hostname>", both built from what pages.tfvars
# declares. `import` blocks are resolved at plan time, so the saved plan the
# pipeline applies already carries the import - no `terraform import` CLI run
# and no local init. An entry is a no-op once the resource is in state, and can
# be removed after the apply that adopts it.
#
# A project with secret env vars cannot be imported: the API never returns the
# value, and the provider refuses. Remove the secrets in the dashboard, import,
# then let this layer set them again from TF_VAR_PAGES_PROJECT_SECRETS - which
# means a window with the secret absent. Schedule it.
#
# A CNAME that already exists for a custom domain with a zone_key must be
# adopted too, or the apply tries to create a second record and the API
# refuses it. Map the hostname to the record's EXISTING ID in
# pages_dns_record_import_ids; the import id is "<zone_id>/<record_id>", with
# the zone ID looked up from the domain's zone_key.
#
# Read the first plan after this lands before approving it. It reconciles what is
# at Cloudflare today against pages.tfvars, and a binding or env var somebody
# added in the dashboard shows up there as a removal.

# The project's existing ID is its declared name, so only the key is listed: a
# different name would import one project and then replace it.
import {
  for_each = var.pages_project_import_keys

  to = module.pages_project[each.key].cloudflare_pages_project.this
  id = "${var.cloudflare_account_id}/${local.projects[each.key].name}"
}

# Domains and records take objects rather than a "<key>/<hostname>" string to
# split, because an import's `to` address may not call a function.
import {
  for_each = local.domain_imports

  to = module.pages_project[each.value.project].cloudflare_pages_domain.this[each.value.hostname]
  id = "${var.cloudflare_account_id}/${local.projects[each.value.project].name}/${each.value.hostname}"
}

import {
  for_each = local.dns_record_imports

  to = module.pages_project[each.value.project].cloudflare_dns_record.this[each.value.hostname]
  id = "${data.cloudflare_zone.this[each.value.zone_key].id}/${each.value.record_id}"
}
