locals {
  # The alert rules are named by hand from one prefix rather than from
  # locals.naming.tf: there are several of them, each needing its own name.
  alert_name_prefix = "${var.project_name}-${var.environment}"
}
