locals {
  # How long the event tables keep rows (see main.events.tf).
  event_table_retention_days = 90

  # The custom tables tenants write to through the Logs Ingestion
  # API, and that obsview reads. Each list is the table's schema *and* the DCR's
  # stream declaration, so the two cannot drift: a column the stream sends but
  # the table lacks is dropped silently, with nothing in any log to say so.
  #
  # `TimeGenerated` is mandatory on every custom table. The sender sets it, so
  # a row records when the thing happened, not when it was ingested. The
  # snapshot tables (Vulnerabilities_CL, Delivery_CL) are the exception: every
  # row carries its run's time.
  event_tables = {
    # One row per run of jay-withers/workflows' container-apps-deploy.yml,
    # written by its last step whatever the outcome.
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

    # Everything operational that isn't a deploy: job heartbeats, drift plans,
    # expiry checks, restore tests. One table with a `Kind` rather than one per
    # source, so a "no events in N days" check covers every emitter at once.
    OpsEvents_CL = [
      { name = "TimeGenerated", type = "datetime" },
      { name = "Repo", type = "string" },
      { name = "Environment", type = "string" },
      # heartbeat | drift | expiry | restore | session | cost-feed
      { name = "Kind", type = "string" },
      # what it is about: a job name, a Terraform root, a secret, a database
      { name = "Name", type = "string" },
      # ok | failed | drifted | expiring | overdue | running
      { name = "Status", type = "string" },
      { name = "Detail", type = "string" },
      { name = "RunUrl", type = "string" },
    ]

    # Daily cost per resource and service, from Cost Management's query API,
    # written nightly by observability's schedule-costs. Each run re-sends the
    # last seven days, because Azure revises a day's figure for about three
    # afterwards, so readers take each UsageDate's rows from the latest run
    # that posted it. ResourceId is the lower-cased ARM ID (empty on rows from
    # before it was sent); ResourceGroup is read from it. Cost is ActualCost
    # before any credit: on a Visual Studio subscription, what the estate
    # would cost on pay-as-you-go.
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

    # Open security findings per repo, written daily by observability's
    # schedule-vulnerabilities as a full snapshot of the estate: every open
    # code-scanning alert (Trivy, CodeQL) and Dependabot alert, and every
    # checkov skip on the default branch. Readers take the rows of the
    # newest run (one RunUrl for the whole estate) that has its
    # `run-complete` row, so a repo archived since drops out and a run that
    # failed partway is never shown as current. A repo with nothing to
    # report still gets one `none` row, so "clean" can be told from "not
    # read". The biggest table by far: the first run (2026-12-02) posted
    # about 6,100 rows, roughly 3 MB, so about 2% of the 0.15 GB daily cap
    # and under 0.3 GB held at 90 days' retention.
    Vulnerabilities_CL = [
      { name = "TimeGenerated", type = "datetime" },
      { name = "Repo", type = "string" },
      # Lower-cased by the sender: trivy | codeql | dependabot | checkov |
      # none (nothing open) | unscanned (no source enabled) | run-complete
      # (the run's last row, written only once every row before it posted),
      # or another code-scanning tool's lower-cased tool.name
      { name = "Tool", type = "string" },
      # critical | high | medium | low | note | waived (checkov skips).
      # Code scanning's security_severity_level; a quality alert without one
      # is mapped down from its rule severity (error -> low, warning and
      # note -> note), so it never counts as high. Dependabot's advisory
      # severity (moderate -> medium).
      { name = "Severity", type = "string" },
      # open | accepted (checkov skips)
      { name = "State", type = "string" },
      { name = "RuleId", type = "string" },
      { name = "CveId", type = "string" },
      { name = "Package", type = "string" },
      # true when a patched version exists; false otherwise, including the
      # tools that have no notion of one (CodeQL, checkov, none rows)
      { name = "Fixable", type = "boolean" },
      # file:line, image or manifest path
      { name = "Location", type = "string" },
      # The rule's description, advisory summary or skip reason. Not
      # `Title`: Log Analytics reserves that column name.
      { name = "Summary", type = "string" },
      { name = "AlertUrl", type = "string" },
      { name = "CreatedAt", type = "datetime" },
      { name = "RunUrl", type = "string" },
    ]

    # What each repo shipped and which vulnerabilities it fixed, written daily
    # by observability's schedule-delivery as a full snapshot of the last 90
    # days. Readers take the newest run that has its `run-complete` row, as
    # for Vulnerabilities_CL, so a missed day repairs itself. `TimeGenerated`
    # is the run's time, the same on every row: Azure Monitor won't keep one
    # months old, so when each thing happened has columns of its own. About
    # 2,750 rows a run when it was added (2026-12), roughly 1 MB.
    Delivery_CL = [
      { name = "TimeGenerated", type = "datetime" },
      { name = "Repo", type = "string" },
      # feat | fix | renovate (a commit on the default branch) | vuln-fixed |
      # run-complete (the run's last row, written only once every row before
      # it posted)
      { name = "Kind", type = "string" },
      # The commit's title, or the CVE or rule that was fixed
      { name = "Summary", type = "string" },
      # critical | high, on vuln-fixed rows only
      { name = "Severity", type = "string" },
      # The first release tag holding the commit. Empty until there is one, and
      # for a released change that isn't in an app's image (CI, docs), which
      # has a ReleasedAt but no deploy to wait for
      { name = "Version", type = "string" },
      # When a fixed vulnerability's alert opened
      { name = "StartedAt", type = "datetime" },
      # When the commit merged, or the alert closed
      { name = "HappenedAt", type = "datetime" },
      # When `Version` was tagged
      { name = "ReleasedAt", type = "datetime" },
      { name = "Url", type = "string" },
      { name = "RunUrl", type = "string" },
    ]
  }
}
