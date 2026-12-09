locals {
  # Tenants look these names up, so they must never change, and carry no
  # random suffix.
  name_suffix = "${var.project_name}-${var.environment}"

  names = {
    application_insights       = substr("appi-${local.name_suffix}", 0, 260)
    container_app_environment  = substr("cae-${local.name_suffix}", 0, 60)
    log_analytics_workspace    = substr("log-${local.name_suffix}", 0, 63)
    monitor_action_group       = substr("mag-${local.name_suffix}", 0, 260)
    monitor_diagnostic_setting = substr("mds-${local.name_suffix}", 0, 260)
    resource_group             = substr("rg-${local.name_suffix}", 0, 90)
  }
}
