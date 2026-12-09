# Every tenant today is agent-shaped traffic, not a public app, so a 4xx here
# is one workload failing to talk to another, not end-user noise. A tenant
# that serves public traffic should get a per-app exclusion.

# A role receiver, not an address: the repo is public and tfvars are committed.
resource "azurerm_monitor_action_group" "this" {
  name                = local.names.monitor_action_group
  resource_group_name = azurerm_resource_group.this.name

  # Max 12 characters; it appears in the email subject.
  short_name = substr(var.project_name, 0, 12)

  # `dynamic` so an empty string means no receiver, not one with no address.
  dynamic "email_receiver" {
    for_each = var.alert_email_address == "" ? [] : [var.alert_email_address]
    content {
      name                    = "configured-address"
      email_address           = email_receiver.value
      use_common_alert_schema = true
    }
  }

  tags = local.tags
}

# A log query rather than a metric alert on jobs' `Executions`: that metric
# was seen not to fire on a real failed execution. Split on the workload name
# because `_ResourceId` is empty in this table.
resource "azurerm_monitor_scheduled_query_rules_alert_v2" "workload_crashed" {
  name                = "alert-${local.alert_name_prefix}-workload-crashed"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  description         = "A container app or job on the shared environment crashed instead of running normally."
  severity            = 1

  # Left unset, Azure deploys `autoMitigate: false`, which re-notifies every
  # evaluation for as long as an incident lasts. Explicit on every rule here.
  auto_mitigation_enabled = true

  # 15 minutes, not 5: log alerts bill per rule by frequency.
  scopes                = [azurerm_log_analytics_workspace.this.id]
  evaluation_frequency  = "PT15M"
  window_duration       = "PT15M"
  target_resource_types = ["Microsoft.OperationalInsights/workspaces"]

  criteria {
    # The table is created on first ingestion, so a plain reference fails on a
    # new workspace, and fuzzy union with one operand still fails: the empty
    # datatable is the second operand that always resolves.
    query = <<-KQL
      union isfuzzy=true
        ContainerAppSystemLogs_CL,
        (datatable(TimeGenerated: datetime, JobName_s: string, ContainerAppName_s: string, Reason_s: string, Log_s: string) [])
      | where Reason_s in ("ContainerCrashing", "BackoffLimitExceeded", "StartError")
      | where isnotempty(JobName_s) or isnotempty(ContainerAppName_s)
      | extend WorkloadName = coalesce(JobName_s, ContainerAppName_s)
      | project TimeGenerated, WorkloadName, Reason_s, Log_s
    KQL

    time_aggregation_method = "Count"
    operator                = "GreaterThan"
    threshold               = 0

    dimension {
      name     = "WorkloadName"
      operator = "Include"
      values   = ["*"]
    }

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

# A silently missed schedule logs nothing; observability's heartbeat check
# catches it via `ops_event_bad`.

# 401s and favicon 404s are background noise any public app gets. Grouping
# by (app, path, status) and needing 3 repeats in a window filters rotating
# scanner probes, which no path list can keep up with; a one-off failure is
# the accepted loss.
resource "azurerm_monitor_scheduled_query_rules_alert_v2" "app_error" {
  name                = "alert-${local.alert_name_prefix}-app-error"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  description         = "A container app on the shared environment returned a 4xx or 5xx response."
  severity            = 2

  auto_mitigation_enabled = true

  scopes                = [azurerm_log_analytics_workspace.this.id]
  evaluation_frequency  = "PT15M"
  window_duration       = "PT15M"
  target_resource_types = ["Microsoft.OperationalInsights/workspaces"]

  criteria {
    # Open question: a cold start may make Envoy return a 5xx before the app
    # runs. ResponseFlags is projected so the first firing settles it; exclude
    # on "UH", not on 503, since an app can return its own.
    query = <<-KQL
      ContainerAppHTTPLogs
      | where StatusCode >= 400 and StatusCode != 401
      | where not (Path == "/favicon.ico" and StatusCode == 404)
      | summarize FailureCount = count(), arg_max(TimeGenerated, Method, ResponseCodeDetails, ResponseFlags)
        by ContainerAppName, Path, StatusCode
      | where FailureCount >= 3
      | project TimeGenerated, ContainerAppName, Method, Path, StatusCode, ResponseCodeDetails, ResponseFlags, FailureCount
    KQL

    time_aggregation_method = "Count"
    operator                = "GreaterThan"
    threshold               = 0

    dimension {
      name     = "ContainerAppName"
      operator = "Include"
      values   = ["*"]
    }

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

# One rule for every OpsEvents_CL emitter, so a new one needs no edit. Only
# the latest row per Kind and Name counts, so a fix clears it on the next good
# row; two days so a missed nightly run doesn't read as fixed.
resource "azurerm_monitor_scheduled_query_rules_alert_v2" "ops_event_bad" {
  name                = "alert-${local.alert_name_prefix}-ops-event-bad"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  description         = "An operational check (Terraform drift, certificate expiry, an overdue job, a session resource left running, a failed cost feed) reported a problem in OpsEvents_CL."
  severity            = 2

  auto_mitigation_enabled = true

  scopes                = [azurerm_log_analytics_workspace.this.id]
  evaluation_frequency  = "PT1H"
  window_duration       = "P2D"
  target_resource_types = ["Microsoft.OperationalInsights/workspaces"]

  criteria {
    query = <<-KQL
      OpsEvents_CL
      | summarize arg_max(TimeGenerated, Status, Detail, RunUrl, Repo) by Kind, Name
      | where Status in ("failed", "drifted", "expiring", "overdue", "running")
      | extend Check = strcat(Kind, ": ", Name)
      | project TimeGenerated, Check, Status, Detail, RunUrl, Repo
    KQL

    time_aggregation_method = "Count"
    operator                = "GreaterThan"
    threshold               = 0

    dimension {
      name     = "Check"
      operator = "Include"
      values   = ["*"]
    }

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

# A broken emitter looks like a quiet, healthy estate. Two days because GitHub
# starts scheduled runs up to eight hours late.
resource "azurerm_monitor_scheduled_query_rules_alert_v2" "ops_events_silent" {
  name                = "alert-${local.alert_name_prefix}-ops-events-silent"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  description         = "Nothing has written to OpsEvents_CL for two days: the checks themselves have stopped."
  severity            = 2

  auto_mitigation_enabled = true

  scopes                = [azurerm_log_analytics_workspace.this.id]
  evaluation_frequency  = "PT1H"
  window_duration       = "P2D"
  target_resource_types = ["Microsoft.OperationalInsights/workspaces"]

  criteria {
    query = <<-KQL
      OpsEvents_CL
      | summarize Rows = count()
    KQL

    time_aggregation_method = "Total"
    metric_measure_column   = "Rows"
    operator                = "LessThan"
    threshold               = 1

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
