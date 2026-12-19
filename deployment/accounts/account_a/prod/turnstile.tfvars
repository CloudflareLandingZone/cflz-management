# Account: account_a, environment: prod - Cloudflare Turnstile widgets. Consumed by the turnstile layer only.
#
#   terraform -chdir=layers/turnstile plan \
#     -var-file=../../accounts/account_a/account.tfvars \
#     -var-file=../../accounts/account_a/prod/turnstile.tfvars
#
# Widgets are account-scoped: hostnames need not match zones.tfvars and are not
# validated, so a typo produces a widget that silently refuses to render rather
# than an error at apply.
#
# A hostname covers its own subdomains, so the apex entries below already serve www.
#
# The keys are state addresses. Renaming one destroys and recreates the widget,
# which issues a new sitekey and breaks every page still carrying the old one.

turnstile_widgets = {
  # Every hostname on a widget shares its secret. Give staging its own widget only
  # if it has its own apex: "example.com" already covers "staging.example.com".
  primary = {
    name = "Primary site (example.com)"
    domains = [
      "example.com",
    ]
    mode = "managed"
  }

  # Share a widget only between hostnames validated by one backend.
  marketing = {
    name = "Marketing sites"
    domains = [
      "example.net",
      "example.org",
    ]
    mode = "managed"
  }
}
