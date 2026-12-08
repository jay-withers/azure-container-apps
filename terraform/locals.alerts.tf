locals {
  # The alert rules and the budget are named by hand rather than in
  # locals.naming.tf: there are several of each type, each needing its own name.
  alert_name_prefix = local.name_suffix
}
