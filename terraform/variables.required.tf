variable "environment" {
  description = "Deployment environment. Drives resource naming, and is part of the environment name tenants resolve by."
  type        = string

  validation {
    condition     = contains(["dev", "stg", "prd"], var.environment)
    error_message = "environment must be one of: dev, stg, prd."
  }
}

variable "alert_email_address" {
  description = "Address the alert action group emails. Set it empty for no receiver. Not committed: CI reads it from the TF_VAR_ALERT_EMAIL_ADDRESS secret github-repos sets on the `dev` environment; a local plan needs TF_VAR_alert_email_address exported."
  type        = string
  sensitive   = true

  validation {
    # A pasted curly quote is invisible in most output.
    condition     = var.alert_email_address == "" || can(regex("^[!-?A-~]+@[!-?A-~]+\\.[!-?A-~]+$", var.alert_email_address))
    error_message = "alert_email_address must be empty or a plain-ASCII email address."
  }
}
