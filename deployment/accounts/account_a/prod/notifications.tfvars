# Account: account_a, environment: prod - Cloudflare Notifications for the prod
# zones. Consumed by the notifications layer only.
#
#   terraform -chdir=layers/notifications plan \
#     -var-file=../../accounts/account_a/account.tfvars \
#     -var-file=../../accounts/account_a/prod/zones.tfvars \
#     -var-file=../../accounts/account_a/prod/notifications.tfvars
#
# Account-wide alerts live in ../notifications.tfvars. This file holds the
# policies that filter on a prod zone, in prod's own state.
#
# NO CREDENTIAL GOES IN THIS FILE. A webhook URL that is its own credential, and
# any cf-webhook-auth value, is set in the TF_VAR_NOTIFICATION_WEBHOOK_SECRETS
# secret of the account_a-prod-plan environment, under the same key.
#
# zone_keys are keys from this folder's zones.tfvars, resolved to zone IDs at
# plan time. Never put a zone ID in `filters`.
#
# The keys are state addresses. Renaming one destroys and recreates the policy
# or webhook. A webhook here is separate from the platform one of the same URL:
# Cloudflare keeps one destination per name, so the names differ.

notification_webhooks = {
  prod_receiver = {
    name = "Prod alert receiver"
    url  = "https://alerts.example.com/cloudflare/prod"
  }
}

notification_policies = {
  # Certificate issuance and renewal problems on the zones that serve traffic.
  # A Universal SSL failure is an outage that starts weeks before anyone notices.
  universal_ssl = {
    name             = "Universal SSL events (prod)"
    alert_type       = "universal_ssl_event_type"
    zone_keys        = ["primary"]
    email_recipients = ["noc@example.com"]
    webhook_keys     = ["prod_receiver"]
  }

  # HTTP DDoS attacks mitigated on the primary zone. Available on every plan.
  http_ddos_primary = {
    name         = "HTTP DDoS attack (example.com)"
    alert_type   = "dos_attack_l7"
    zone_keys    = ["primary"]
    webhook_keys = ["prod_receiver"]
  }
}
