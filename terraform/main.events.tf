# `Monitoring Metrics Publisher` on the rule decides who may send. No pipeline
# identity may create role assignments, so github-repos grants it.

# azapi: azurerm can manage a table's retention but not create its schema.
resource "azapi_resource" "event_table" {
  for_each = local.event_tables

  type      = "Microsoft.OperationalInsights/workspaces/tables@2022-10-01"
  name      = each.key
  parent_id = azurerm_log_analytics_workspace.this.id

  body = {
    properties = {
      schema = {
        name    = each.key
        columns = each.value
      }
      # 90 days, past the free 31, so observability's longest range has data.
      retentionInDays = local.event_table_retention_days
    }
  }
}

resource "azurerm_monitor_data_collection_endpoint" "events" {
  name                = "dce-${var.project_name}-${var.environment}"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location

  # Runners and jobs have no private network; the role assignment is what
  # keeps writes to known identities.
  public_network_access_enabled = true

  tags = local.tags
}

resource "azurerm_monitor_data_collection_rule" "events" {
  name                        = "dcr-${var.project_name}-events-${var.environment}"
  resource_group_name         = azurerm_resource_group.this.name
  location                    = azurerm_resource_group.this.location
  data_collection_endpoint_id = azurerm_monitor_data_collection_endpoint.events.id

  destinations {
    log_analytics {
      name                  = "workspace"
      workspace_resource_id = azurerm_log_analytics_workspace.this.id
    }
  }

  dynamic "stream_declaration" {
    for_each = local.event_tables

    content {
      stream_name = "Custom-${stream_declaration.key}"

      dynamic "column" {
        for_each = stream_declaration.value

        content {
          name = column.value.name
          type = column.value.type
        }
      }
    }
  }

  # Shaping happens in the sender, where it can be tested.
  dynamic "data_flow" {
    for_each = local.event_tables

    content {
      streams       = ["Custom-${data_flow.key}"]
      destinations  = ["workspace"]
      output_stream = "Custom-${data_flow.key}"
      transform_kql = "source"
    }
  }

  tags = local.tags

  # A data flow into a table that does not exist yet is rejected by ARM.
  depends_on = [azapi_resource.event_table]
}
