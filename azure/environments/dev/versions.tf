terraform {
  required_version = ">= 1.14.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.16"
    }
  }

  # The storage account and container come from a file that is not committed. See docs/runbook.md.
  # A lease on the state file is the lock.
  backend "azurerm" {
    use_azuread_auth = true
  }
}
