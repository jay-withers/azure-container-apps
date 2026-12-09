locals {
  # Shared by every tenant: reaching it stops all ingestion for the day.
  log_daily_quota_gb = 0.15

  # Before the cap, since hitting it stops the logs that would report it.
  log_quota_alert_gb = local.log_daily_quota_gb * 0.8
}
