output "turnstile_sitekeys" {
  description = "Logical key => sitekey: the value each page embeds to use the widget. Public - it is served to every visitor."
  value       = module.turnstile.sitekeys
}

output "turnstile_domain_coverage" {
  description = "Hostname => the widget key covering it. Subdomains are not listed: an entry for \"example.com\" also covers \"www.example.com\"."
  value       = module.turnstile.domain_coverage
}

output "turnstile_widgets" {
  description = "Full per-widget record: id, sitekey, mode, hostnames, region and Cloudflare's own `deployed_via` / `last_modified_via`. Those last two are the drift signal - anything but \"api\" means the widget was last touched in the dashboard or by wrangler rather than by this pipeline."
  value       = module.turnstile.widgets
}

# The /siteverify secrets (module.turnstile.secrets) are deliberately not exported,
# to keep them out of root outputs. They are still in this layer's state. A secret
# cannot be rotated in place: a new secret means a new widget and a new sitekey.
