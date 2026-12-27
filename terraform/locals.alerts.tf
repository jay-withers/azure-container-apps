locals {
  # The alert rule and the budget are named by hand rather than in
  # locals.naming.tf, from this shared prefix.
  alert_name_prefix = local.name_suffix
}
