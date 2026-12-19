# Cloudflare Notifications: which events are sent where.
#
# Delivery is not verified at plan or apply; check the notification_webhooks
# output.
module "notifications" {
  source  = "CloudflareLandingZone/lz-notifications/cloudflare"
  version = "1.0.0"

  account_id = var.cloudflare_account_id

  webhooks = local.webhooks

  # From notifications.tfvars or TF_VAR_notification_webhook_secrets, never
  # both - see locals.tf.
  webhook_urls    = local.webhook_urls
  webhook_secrets = local.webhook_secrets

  policies = local.policies
}
