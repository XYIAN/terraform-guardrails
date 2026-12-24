provider "azurerm" {
  # The identities of the workflow may not register resource providers. See docs/runbook.md.
  resource_provider_registrations = "none"
  storage_use_azuread             = true

  features {
    storage {
      # Nothing outside the network can reach the files, and that includes Terraform.
      data_plane_available = false
    }
  }
}

data "azurerm_client_config" "current" {}

data "azurerm_resource_group" "this" {
  name = local.prefix
}

locals {
  project     = "guardrails"
  environment = "prod"
  prefix      = "${local.project}-${local.environment}"
}

module "document_store" {
  source = "../../modules/document-store"

  name                = local.prefix
  suffix              = substr(sha1(data.azurerm_client_config.current.subscription_id), 0, 6)
  resource_group_name = data.azurerm_resource_group.this.name
  location            = var.location
  tenant_id           = data.azurerm_client_config.current.tenant_id
  address_space       = "10.20.0.0/24"
  replication_type    = "ZRS"
  retention_days      = 90

  tags = {
    Project     = local.project
    Environment = local.environment
    ManagedBy   = "terraform"
  }
}
