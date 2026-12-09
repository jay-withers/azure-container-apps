# A tenant's workload may live in its own resource group, but must be in the
# same region as this environment.
resource "azurerm_container_app_environment" "this" {
  name                       = local.names.container_app_environment
  resource_group_name        = azurerm_resource_group.this.name
  location                   = azurerm_resource_group.this.location
  log_analytics_workspace_id = azurerm_log_analytics_workspace.this.id

  # Inferred in azurerm 4.x, but 5.x defaults it to "", a perpetual diff.
  logs_destination = "log-analytics"

  # Azure returns a Consumption profile whatever is declared, so leaving this
  # out is a permanent diff. Never add a Dedicated one: it carries a standing
  # charge.
  workload_profile {
    name                  = "Consumption"
    workload_profile_type = "Consumption"
    minimum_count         = 0
    maximum_count         = 0
  }

  tags = local.tags
}
