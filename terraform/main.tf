# This configuration is the shared half of a two-part split: it owns the
# Container Apps environment and the observability stack that every project
# deploys onto, and nothing else. Key Vaults, managed identities, databases and
# the workloads themselves belong to the project that needs them, in that
# project's own repository and resource group.
#
# The boundary is deliberate. A tenant can be created, changed and destroyed
# without touching this configuration, and its secrets live in a vault no other
# tenant's identity can read.
#
# Names are in locals.naming.tf.
resource "azurerm_resource_group" "this" {
  name     = local.names.resource_group
  location = var.location
  tags     = local.tags
}
