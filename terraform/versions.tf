terraform {
  required_version = ">= 1.9"

  # Partial: per-environment values live in backends/<env>.hcl.
  #   terraform init -backend-config=backends/dev.hcl
  # Anything not touching state must init with -backend=false, or this prompts.
  backend "azurerm" {}

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.0"
    }
    # Nothing here uses it any more: it was the archived Azure/naming module's.
    # It stays until the apply that destroys that module's two orphaned
    # random_string resources has run, since destroying them needs the
    # provider; remove it (and its lock entry) after that.
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }

    # Only for the custom tables (main.events.tf): azurerm can manage a
    # table's retention but not create its schema.
    azapi = {
      source  = "Azure/azapi"
      version = "~> 2.0"
    }
  }
}

provider "azurerm" {
  features {
    resource_group {
      # False on purpose: with this true, `terraform destroy` fails whenever
      # Azure has parked anything in the group that Terraform doesn't manage.
      prevent_deletion_if_contains_resources = false
    }
  }

  use_oidc = true
}

provider "azapi" {
  use_oidc = true
}
