# One shared workspace, so one alert covers every tenant and all ingestion
# stays inside one free grant.
resource "azurerm_log_analytics_workspace" "this" {
  name                = local.names.log_analytics_workspace
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  sku                 = "PerGB2018"

  # 30 days is both the provider minimum and free.
  retention_in_days = 30

  daily_quota_gb = local.log_daily_quota_gb

  tags = local.tags
}

resource "azurerm_application_insights" "this" {
  name                = local.names.application_insights
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  application_type    = "web"
  workspace_id        = azurerm_log_analytics_workspace.this.id

  daily_data_cap_in_gb = 0.1

  tags = local.tags
}

# Only HTTP logs: console and system logs already arrive via
# `log_analytics_workspace_id`, so a setting for them would ingest each line
# twice against the shared cap. HTTP logs bill per request, so a high-traffic
# tenant could move the cap.
resource "azurerm_monitor_diagnostic_setting" "http_logs" {
  name                       = local.names.monitor_diagnostic_setting
  target_resource_id         = azurerm_container_app_environment.this.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.this.id

  enabled_log {
    category = "ContainerAppHTTPLogs"
  }
}

# No `AllMetrics`: metrics are already in the free platform metric store.
