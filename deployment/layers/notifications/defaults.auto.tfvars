# Layer notifications - platform baseline. Auto-loaded from this directory.

# Switch a single policy off with `enabled = false` in its notifications.tfvars.
default_policy_enabled = true

# Empty allows any recipient domain. Set it to your organisation's domains.
allowed_email_domains = []

# A type listed here is required in every folder that runs this layer,
# environment folders included. Available types depend on plan and products;
# universal_ssl_event_type and incident_alert are available on every plan.
required_alert_types = []

# Alerts and the cf-webhook-auth secret should not cross the internet in clear.
allow_insecure_webhook_urls = false
