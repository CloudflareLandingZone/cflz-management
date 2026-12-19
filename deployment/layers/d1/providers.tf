# The token is read from CLOUDFLARE_API_TOKEN
#
# Minimum token scope for this layer:
#   Account D1:Edit   the databases, the name lookup in imports.tf, and the
#                     migration step that runs after apply with this same
#                     token - wrangler applies a migration through D1's query
#                     endpoint, which takes Edit
#
# Nothing zone-scoped: a D1 database is reached only through a Worker binding,
# which the workers layer writes with its own token.
#
# D1:Edit can read and change every row in every database on the account. Keep
# this token to this layer's environment; the workers layer needs only D1:Read.
provider "cloudflare" {}
