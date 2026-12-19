# Layer turnstile - platform baseline. Auto-loaded from this directory.

# Cloudflare's recommended mode. A widget can set its own `mode`.
default_widget_mode = "managed"

# "china" is a separate widget network for mainland performance and cannot be changed
# after creation, so it has to be a per-widget decision, never a silent default.
default_widget_region = "world"

# Cloudflare's Enterprise ceiling (10 on other plans). A hostname already covers its
# subdomains.
max_domains_per_widget = 200

# Off-label removes Cloudflare branding (Enterprise entitlement).
allow_offlabel_widgets = false

# Cloudflare requires its privacy addendum to be accepted before invisible mode is used.
invisible_mode_privacy_addendum_accepted = false
