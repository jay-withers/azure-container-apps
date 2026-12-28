# azure-container-apps

A shared Azure Container Apps environment that any project can deploy onto.

This repository owns the environment and the observability behind it, and
little else: the event tables tenants report deploys and operations into.
**Nothing here bills while idle**: there is no container registry, no workload
profile and no database server (the shared Postgres server was removed in
2026-11, once nothing used it), and all ingestion stays inside the Log
Analytics free grant.

## What is shared, and what is not

| | Owned here | Owned by each project |
|---|---|---|
| Container Apps environment | yes | |
| Log Analytics workspace | yes | |
| Application Insights | yes | |
| HTTP request logs (`ContainerAppHTTPLogs`) | yes | |
| Log-quota alert and a budget | yes | |
| `Deployments_CL`, `OpsEvents_CL`, `Costs_CL`, `Vulnerabilities_CL`, `Delivery_CL` and their ingestion endpoint and rule | yes | sends rows |
| Resource group | for the above | its own |
| Key Vault | | its own |
| Managed identity | | its own |
| Container apps and jobs | | its own |
| Storage, anything else | | its own |

There is no Aspire dashboard. It was enabled on the environment, never used,
and taken out of the config on 2026-11-20 (gone once dev is applied). It was
also the only thing here that could explain Container Apps spend billed to
this resource group, which hosts no apps, though that was not confirmed by
meter. It was an `azapi_resource`
(`Microsoft.App/managedEnvironments/dotNetComponents`) if it is ever wanted
back.

The split is deliberate. A project can be created, changed and destroyed without
touching this repository, and its secrets sit in a vault no other project's
identity can read.

**Sending events** needs `Monitoring Metrics Publisher` on the events rule,
granted to each repo's deploy identity in github-repos (a role assignment no
pipeline here may create). The shared deploy workflow writes a `Deployments_CL`
row on every deploy by itself; jobs write `OpsEvents_CL` heartbeats, and observability writes nightly `Costs_CL` and daily `Vulnerabilities_CL` and `Delivery_CL` rows.

**A container app or job may live in a different resource group from its
environment, but not a different region.** Everything deploying here must be in
`northeurope`.

## Onboarding a project

Resolve the environment by name rather than reading this repository's state —
no shared credentials, and the coupling stays a convention rather than a lock:

```hcl
data "azurerm_container_app_environment" "platform" {
  name                = var.platform_environment_name      # cae-platform-dev
  resource_group_name = var.platform_resource_group_name   # rg-platform-dev
}

data "azurerm_application_insights" "platform" {
  name                = var.platform_app_insights_name     # appi-platform-dev
  resource_group_name = var.platform_resource_group_name
}

resource "azurerm_container_app_job" "example" {
  name                         = "caj-example-dev-scan"
  container_app_environment_id = data.azurerm_container_app_environment.platform.id
  resource_group_name          = azurerm_resource_group.mine.name
  location                     = azurerm_resource_group.mine.location
  # ...
}
```

`make outputs` prints the current values.

### Two things to get right

**Do not set `command` on a container.** The image's `ENTRYPOINT` already names
its own executable, and setting it again in Terraform creates a second source of
truth that is not versioned with the code that defines it. market-agent took a
full outage in September 2026 from exactly this: a `command` under
`lifecycle { ignore_changes }` went stale against a renamed console script, and
every workload crash-looped on `executable file not found`. Use `args` to pick a
subcommand; let the image own the entrypoint.

**A job name must fit 32 characters**, and a name cut to length (`substr` in
`locals.naming.tf`, as the old naming module did) is cut silently rather than
failing. `caj-<project>-<env>-<workload>` is the shape; check with
`terraform console` before committing to a name.

### Plan `dev` only

A project's Terraform resolves this environment with a data source, so a plan
against an environment that has not been applied fails at plan time — reporting
a CI failure for something that is not a defect. Only `dev` is ever applied, so
a project's CI should plan `dev` alone rather than copying the dev/stg/prd
matrix used here.

## Alerting

One log-query rule against the shared workspace, **log quota**. The 0.15
GB/day cap is shared, and reaching it stops ingestion for every project for
the rest of the day, which blinds everything that reads logs. Evaluated
hourly, firing at 80% of the cap.

Crashes, HTTP errors, problems reported in `OpsEvents_CL` (drift, expiring
certificates, overdue jobs, resources left running, failed feeds) and a
silent `OpsEvents_CL` are not alerted on. The **daily estate check**, a Claude
scheduled task, reads them each morning through observability's MCP server
and reports in one factory issue. See factory's
[daily estate check plan](https://github.com/jay-withers/factory/blob/main/docs/plans/daily-estate-check.md).
The four rules that used to cover them were removed in December 2026, and git
history has them.

A **budget** on this resource group (`monthly_budget_amount`, default 5)
notifies at 80% actual and 100% forecast spend. Nothing here bills while
idle, so it is a backstop for a mistake, such as a workload profile attached
by hand. Each tenant's spend is its own group's budget.

The log-quota alert goes to the address in `var.alert_email_address` (the
budget notifies the subscription's Owner role). The address is never
committed: CI reads it from a `dev` environment variable set by github-repos.

## Bootstrapping

Once, before the first apply:

```bash
az provider register --namespace Microsoft.App
az provider register --namespace Microsoft.OperationalInsights
az provider register --namespace Microsoft.Insights
```

The state container comes from github-repos (its `state_consumers` entry), not
from here. Don't create it with `az storage container create`: github-repos
would then fail to create it and need an `import`. On a fresh subscription,
apply just that container in github-repos first, because github-repos' full
apply looks up this repo's environment and events rule (factory's
[greenfield guide](https://github.com/jay-withers/factory/blob/main/docs/greenfield.md)
has the order).

`Microsoft.App` genuinely needs this — the environment fails with
`MissingSubscriptionRegistration` on a subscription where it has never been
registered.

Then apply dev by merging (see CI/CD below).
`make plan ENV=dev` previews it locally; `make apply` is only for stg or prd,
if they are ever brought up.

## Environments

`terraform/environments/{dev,stg,prd}.tfvars` are the per-environment inputs.
**Only `dev` is planned in CI and applied**, because only `dev` has an Azure
identity; CI validates all three. The plumbing is kept so that changing this is
a decision rather than a rebuild.

These files are committed intentionally. Do not put secrets in them — gitleaks
scans as a backstop.

## State

State lives in an Azure storage account shared with the other Terraform root
configurations, in a container of this repository's own name. The
`backend "azurerm" {}` block is **partial**: per-environment values are in
`terraform/backends/<env>.hcl`.

The consequence is that a plain `terraform init` prompts, and fails outright
under `-input=false`. Anything not touching state must use `init -backend=false`
— `make init` and `make validate` both do. `terraform console`, unlike
`validate`, needs a real backend.

## Commands

Once per machine, set up the tools with
[jay-withers/toolchain](https://github.com/jay-withers/toolchain), which
installs [mise](https://mise.jdx.dev). `mise.toml` pins Terraform, TFLint,
terraform-docs, Checkov and pre-commit, and CI installs the same versions.

```bash
make install    # mise tools and pre-commit hooks
make lint       # every hook against every file
make fmt        # terraform fmt -recursive
make validate   # init + validate, no Azure credentials
make plan       # init + plan     (ENV=dev|stg|prd, default dev)
make apply      # init + apply    (stg/prd only, if ever; dev is applied by cd-terraform)
make outputs    # the values a project needs to point at this environment
```

Generated input/output reference: [`terraform/README.md`](terraform/README.md).

## CI/CD

Every workflow is a thin caller of a shared one in
[jay-withers/workflows](https://github.com/jay-withers/workflows), pinned by
SHA. Required checks: `pre-commit / Pre-commit`, `terraform / Terraform` and
`terraform-plan`.

- **ci-pre-commit**: every hook (fmt, validate, docs, TFLint and Checkov per
  environment, the file-layout check, gitleaks, actionlint).
- **ci-terraform**: credential-free validate of all three environments, then
  a real plan of dev, commented on the PR.
- **ci-codeql**: CodeQL code scanning of the workflows.
- **cd-terraform**: applies dev on merge. A plan that
  deletes or replaces anything applies nothing: it opens a
  `terraform-pending` issue, and **Actions → cd-terraform → Run workflow**
  applies it.
- **cd-tag**: a semver tag and release on every merge to `main`.
- **schedule-drift**: a nightly plan of dev, recorded in `OpsEvents_CL`, so
  drift shows in observability and the daily estate check.
- **manual-terraform-unlock**: releases a stuck state lock, given the lock ID
  from an "Error acquiring the state lock" message.

The state container, the OIDC identity and the `dev` environment's variables
come from [github-repos](https://github.com/jay-withers/github-repos), as do
this repo's settings and required checks.
