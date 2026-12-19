# Account: account_a - Cloudflare Notifications. Consumed by the notifications layer only.
#
#   terraform -chdir=layers/notifications plan \
#     -var-file=../../accounts/account_a/account.tfvars \
#     -var-file=../../accounts/account_a/notifications.tfvars
#
# NO CREDENTIAL GOES IN THIS FILE. A Slack, Discord, Google Chat, Feishu or Teams
# webhook URL is the credential for that channel: leave `url` out here and set
# the whole URL in the TF_VAR_NOTIFICATION_WEBHOOK_SECRETS secret of the
# account_a-plan environment, under the same key. The same secret carries any
# cf-webhook-auth value. The plan refuses a credential-shaped URL in this file.
#
# Account-wide alerts only. This folder has no zone inventory, so a policy that
# filters on zone_keys belongs in the environment that owns the zone - see
# prod/notifications.tfvars.
#
# Before the first apply, check for policies created in the dashboard - see
# layers/notifications/imports.tf - or every alert they cover arrives twice.
#
# The keys are state addresses. Renaming one destroys and recreates the policy
# or webhook.

notification_webhooks = {
  # A generic receiver whose URL carries no credential, so the URL can live
  # here. Cloudflare proves itself to it with cf-webhook-auth, supplied as
  # TF_VAR_NOTIFICATION_WEBHOOK_SECRETS = {"ops_receiver":{"secret":"<random>"}}.
  ops_receiver = {
    name = "Ops alert receiver"
    url  = "https://alerts.example.com/cloudflare"
  }

  # A Slack channel. The URL is the credential, so it is not here: uncomment
  # once TF_VAR_NOTIFICATION_WEBHOOK_SECRETS carries
  # {"noc_slack":{"url":"https://hooks.slack.com/services/..."}}.
  # noc_slack = {
  #   name = "NOC Slack"
  # }
}

notification_policies = {
  # Cloudflare's own incidents, account-wide. Available on every plan.
  cloudflare_incidents = {
    name             = "Cloudflare incidents (major and critical)"
    alert_type       = "incident_alert"
    email_recipients = ["noc@example.com"]
    webhook_keys     = ["ops_receiver"]
    filters = {
      incident_impact = ["INCIDENT_IMPACT_MAJOR", "INCIDENT_IMPACT_CRITICAL"]
    }
  }
}
