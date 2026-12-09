terraform {
  required_version = ">= 1.9"

  # Anything not touching state must init with -backend=false, or this prompts.
  backend "azurerm" {}

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.0"
    }
    # Unused; kept until the apply that destroys the two orphaned
    # random_string resources has run, then remove it and its lock entry.
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }

    azapi = {
      source  = "Azure/azapi"
      version = "~> 2.0"
    }
  }
}

provider "azurerm" {
  features {
    resource_group {
      # With true, destroy fails whenever Azure parks unmanaged things here.
      prevent_deletion_if_contains_resources = false
    }
  }

  use_oidc = true
}

provider "azapi" {
  use_oidc = true
}
