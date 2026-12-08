locals {
  # Resource names, written out rather than taken from the archived
  # Azure/naming/azurerm registry module. Each is that module's formula
  # (0.4.4, no prefix): `<abbreviation>-<project>-<environment>`, cut to the
  # resource's length limit, so every name is byte-identical to the one the
  # module gave. Tenants resolve the environment, workspace and resource group
  # by these names, so they must never change. Both parts are validated
  # non-empty, so nothing needs the module's `compact`. No random suffix (the
  # module's `name_unique`) anywhere: tenants could not look it up.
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
