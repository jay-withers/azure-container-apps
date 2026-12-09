locals {
  event_table_retention_days = 90

  # Each list is both the table schema and the DCR stream declaration, so they
  # can't drift: a column the table lacks is dropped silently.
  event_tables = {
    Deployments_CL = [
      { name = "TimeGenerated", type = "datetime" },
      { name = "Repo", type = "string" },
      { name = "App", type = "string" },
      { name = "Environment", type = "string" },
      { name = "Version", type = "string" },
      { name = "PreviousVersion", type = "string" },
      # success | rolled_back | failed | untested
      { name = "Outcome", type = "string" },
      # renovate | manual, from the merge commit's author
      { name = "Trigger", type = "string" },
      { name = "CommitSha", type = "string" },
      { name = "RunUrl", type = "string" },
      { name = "LeadTimeSec", type = "int" },
    ]

    # One table with a `Kind`, so one "no events" check covers every emitter.
    OpsEvents_CL = [
      { name = "TimeGenerated", type = "datetime" },
      { name = "Repo", type = "string" },
      { name = "Environment", type = "string" },
      # heartbeat | drift | expiry | restore | session | cost-feed
      { name = "Kind", type = "string" },
      { name = "Name", type = "string" },
      # ok | failed | drifted | expiring | overdue | running
      { name = "Status", type = "string" },
      { name = "Detail", type = "string" },
      { name = "RunUrl", type = "string" },
    ]

    # Each run re-sends the last seven days, since Azure revises a day's figure
    # for about three. Cost is ActualCost before any credit.
    Costs_CL = [
      { name = "TimeGenerated", type = "datetime" },
      { name = "UsageDate", type = "datetime" },
      { name = "ResourceGroup", type = "string" },
      { name = "ServiceName", type = "string" },
      { name = "ResourceId", type = "string" },
      { name = "Cost", type = "real" },
      { name = "Currency", type = "string" },
      { name = "RunUrl", type = "string" },
    ]

    # A full snapshot per run; readers take the newest run with its
    # `run-complete` row, so a partial run is never shown as current.
    Vulnerabilities_CL = [
      { name = "TimeGenerated", type = "datetime" },
      { name = "Repo", type = "string" },
      # trivy | codeql | dependabot | checkov | none | unscanned | run-complete
      { name = "Tool", type = "string" },
      # critical | high | medium | low | note | waived
      { name = "Severity", type = "string" },
      # open | accepted (checkov skips)
      { name = "State", type = "string" },
      { name = "RuleId", type = "string" },
      { name = "CveId", type = "string" },
      { name = "Package", type = "string" },
      { name = "Fixable", type = "boolean" },
      { name = "Location", type = "string" },
      # Not `Title`: Log Analytics reserves that column name.
      { name = "Summary", type = "string" },
      { name = "AlertUrl", type = "string" },
      { name = "CreatedAt", type = "datetime" },
      { name = "RunUrl", type = "string" },
    ]

    # TimeGenerated is the run's time: Azure Monitor won't keep rows months
    # old, so each event's own time has its own columns.
    Delivery_CL = [
      { name = "TimeGenerated", type = "datetime" },
      { name = "Repo", type = "string" },
      # feat | fix | renovate | vuln-fixed | run-complete
      { name = "Kind", type = "string" },
      { name = "Summary", type = "string" },
      # critical | high, on vuln-fixed rows only
      { name = "Severity", type = "string" },
      { name = "Version", type = "string" },
      { name = "StartedAt", type = "datetime" },
      { name = "HappenedAt", type = "datetime" },
      { name = "ReleasedAt", type = "datetime" },
      { name = "Url", type = "string" },
      { name = "RunUrl", type = "string" },
    ]
  }
}
