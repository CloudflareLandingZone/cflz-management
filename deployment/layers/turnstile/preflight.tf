resource "terraform_data" "preflight" {
  input = {
    turnstile_widgets = length(var.turnstile_widgets)
    # Shown in the plan: a region change replaces the widget and issues a new sitekey.
    widget_regions = { for key, widget in local.widgets : key => widget.region }
  }

  lifecycle {
    precondition {
      condition     = var.allow_offlabel_widgets || length(local.offlabel_widgets) == 0
      error_message = "These widgets set offlabel = true, which removes Cloudflare branding: ${join(", ", local.offlabel_widgets)}. Off-label is an Enterprise entitlement. Set allow_offlabel_widgets = true in layers/turnstile/defaults.auto.tfvars, or drop the flag."
    }

    # Cloudflare's own condition for the mode, not this repository's.
    precondition {
      condition     = var.invisible_mode_privacy_addendum_accepted || length(local.invisible_widgets) == 0
      error_message = "These widgets use invisible mode: ${join(", ", local.invisible_widgets)}. Cloudflare requires its privacy addendum to be accepted before invisible mode is used. Accept it and set invisible_mode_privacy_addendum_accepted = true in layers/turnstile/defaults.auto.tfvars, or use managed or non-interactive."
    }
  }
}
