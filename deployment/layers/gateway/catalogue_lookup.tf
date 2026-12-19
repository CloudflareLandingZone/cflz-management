# Cloudflare's own catalogues of content categories, security categories and
# applications, used to resolve the names in tfvars to the numeric IDs Gateway
# expressions match on (`any(app.ids[*] in {606})`). A wrong ID is a rule that
# silently matches nothing rather than an error.
#
# Both need Zero Trust:Read on the account token and nothing else.

data "cloudflare_zero_trust_gateway_categories_list" "this" {
  account_id = var.cloudflare_account_id
}

# The endpoint returns applications and app types in one list: an application's
# `id` matches `app.ids`, a type's `id` matches `app.type.ids`. locals.tf splits
# the two.
#
# max_items: the data source defaults to 1000 and Cloudflare publishes several
# thousand applications. A truncated catalogue fails silently - the missing name
# is reported by preflight as one Cloudflare does not know.
data "cloudflare_zero_trust_gateway_app_types_list" "this" {
  account_id = var.cloudflare_account_id
  max_items  = 10000
}
