locals {
  widgets = {
    for key, widget in var.turnstile_widgets : key => merge(widget, {
      mode   = coalesce(widget.mode, var.default_widget_mode)
      region = coalesce(widget.region, var.default_widget_region)
    })
  }

  # Consumed by preflight.tf. Cross-widget checks (duplicate names, overlapping
  # hostnames, the hostname ceiling) are in the module.
  offlabel_widgets = sort([
    for key, widget in local.widgets : key if widget.offlabel
  ])

  invisible_widgets = sort([
    for key, widget in local.widgets : key if widget.mode == "invisible"
  ])
}
