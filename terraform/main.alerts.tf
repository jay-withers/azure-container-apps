resource "azurerm_monitor_action_group" "this" {
  name                = local.names.monitor_action_group
  resource_group_name = azurerm_resource_group.this.name

  # Max 12 characters; it appears in the email subject.
  short_name = substr(var.project_name, 0, 12)

  # `dynamic` so an empty string means no receiver, not one with no address.
  dynamic "email_receiver" {
    for_each = nonsensitive(var.alert_email_address == "") ? [] : ["configured-address"]
    content {
      name                    = email_receiver.value
      email_address           = var.alert_email_address
      use_common_alert_schema = true
    }
  }

  tags = local.tags
}

# Hitting `daily_quota_gb` stops ingestion for every tenant, silently
# disabling every log alert, and no metric reports it.
resource "azurerm_monitor_scheduled_query_rules_alert_v2" "log_quota" {
  name                = "alert-${local.alert_name_prefix}-log-quota"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  description         = "Shared log ingestion is approaching the workspace daily cap, past which logging stops for every tenant."
  severity            = 2

  auto_mitigation_enabled = true

  scopes                = [azurerm_log_analytics_workspace.this.id]
  evaluation_frequency  = "PT1H"
  window_duration       = "P1D"
  target_resource_types = ["Microsoft.OperationalInsights/workspaces"]

  criteria {
    # IsBillable: free data types don't count towards the cap.
    query = <<-KQL
      Usage
      | where TimeGenerated > ago(1d) and IsBillable == true
      | summarize IngestedGb = sum(Quantity) / 1024
    KQL

    time_aggregation_method = "Total"
    metric_measure_column   = "IngestedGb"
    operator                = "GreaterThan"
    threshold               = local.log_quota_alert_gb

    failing_periods {
      minimum_failing_periods_to_trigger_alert = 1
      number_of_evaluation_periods             = 1
    }
  }

  action {
    action_groups = [azurerm_monitor_action_group.this.id]
  }

  tags = local.tags
}

# No standing cost here, so this is a backstop for mistakes (a workload profile
# added by hand, a resource left in the portal), not growth.
resource "azurerm_consumption_budget_resource_group" "this" {
  name              = "budget-${local.alert_name_prefix}"
  resource_group_id = azurerm_resource_group.this.id

  amount     = var.monthly_budget_amount
  time_grain = "Monthly"

  time_period {
    start_date = var.budget_start_date
  }

  notification {
    enabled        = true
    threshold      = 80
    threshold_type = "Actual"
    operator       = "GreaterThan"
    contact_roles  = ["Owner"]
  }

  notification {
    enabled        = true
    threshold      = 100
    threshold_type = "Forecasted"
    operator       = "GreaterThan"
    contact_roles  = ["Owner"]
  }

  lifecycle {
    # Azure refuses a past-month start date on create but reports the stored
    # one after, so tracking it replaces the budget every new month.
    ignore_changes = [time_period[0].start_date]
  }
}
