# Adopts Pages projects, custom domains and CNAMEs that already exist. A project
# name is unique per account, so applying over an existing one fails, after the
# plan was approved. List what is there first:
#
#   curl -s -H "Authorization: Bearer $CLOUDFLARE_API_TOKEN" \
#     "https://api.cloudflare.com/client/v4/accounts/<account_id>/pages/projects" \
#     | jq -r '.result[] | [.name, .subdomain, (.domains | join(","))] | @tsv'
#
# For each project that matches one in pages.tfvars, add its logical key to
# pages_project_import_keys; for each of its custom domains that already exists,
# add the hostname under that key in pages_domain_import_hostnames. Both go in
# the pages.tfvars that declares the project, never in this file: this code runs
# in every folder that runs the layer. The pipeline's saved plan carries the
# import; no `terraform import` run is needed. An entry is a no-op once the
# resource is in state, and can be removed after the apply that adopts it.
#
# A project with secret env vars cannot be imported: the API never returns the
# value, and the provider refuses. Remove the secrets in the dashboard, import,
# then let this layer set them again from TF_VAR_PAGES_PROJECT_SECRETS. The
# secret is absent until that apply.
#
# An existing CNAME for a custom domain with a zone_key must be adopted too, or
# the API refuses the second record. Map the hostname to the record's existing
# ID in pages_dns_record_import_ids.
#
# In the first plan after adopting, a binding or env var added in the dashboard
# shows up as a removal.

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
