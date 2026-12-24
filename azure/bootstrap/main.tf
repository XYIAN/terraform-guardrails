provider "azurerm" {
  resource_provider_registrations = "none"
  resource_providers_to_register = [
    "Microsoft.KeyVault",
    "Microsoft.ManagedIdentity",
    "Microsoft.Network",
    "Microsoft.Storage",
  ]
  storage_use_azuread = true

  features {
    storage {
      data_plane_available = false
    }
  }
}

data "azurerm_client_config" "current" {}

locals {
  project         = "guardrails"
  environments    = toset(["dev", "prod"])
  suffix          = substr(sha1(data.azurerm_client_config.current.subscription_id), 0, 6)
  subscription_id = "/subscriptions/${data.azurerm_client_config.current.subscription_id}"

  tags = {
    Project     = local.project
    Environment = "shared"
    ManagedBy   = "terraform"
  }
}

resource "azurerm_resource_group" "state" {
  name     = "${local.project}-state"
  location = var.location
  tags     = local.tags
}

module "state_key" {
  source = "../modules/customer-managed-key"

  name                = "${local.project}-state-${local.suffix}"
  resource_group_name = azurerm_resource_group.state.name
  location            = var.location
  tenant_id           = data.azurerm_client_config.current.tenant_id
  tags                = local.tags
}

module "state_storage" {
  source = "../modules/private-storage"

  name                = "${local.project}state${local.suffix}"
  resource_group_name = azurerm_resource_group.state.name
  location            = var.location
  containers          = setunion(local.environments, ["bootstrap"])
  encryption_key      = module.state_key.encryption_key
  replication_type    = "GZRS"
  retention_days      = 365
  tags                = local.tags

  # Runners of GitHub have no fixed address. Reading the state still needs an identity with a role.
  open_to_internet = true
}

resource "azurerm_management_lock" "state" {
  name       = "state"
  scope      = module.state_storage.id
  lock_level = "CanNotDelete"
  notes      = "Holds the Terraform state of every environment."
}

resource "azurerm_resource_group" "environment" {
  for_each = local.environments

  name     = "${local.project}-${each.key}"
  location = var.location
  tags     = merge(local.tags, { Environment = each.key })
}

module "plan_identity" {
  source   = "../modules/github-identity"
  for_each = local.environments

  name                = "${local.project}-${each.key}-plan"
  resource_group_name = azurerm_resource_group.state.name
  location            = var.location
  github_repository   = var.github_repository
  github_environment  = "azure-${each.key}-plan"
  tags                = local.tags
}

module "apply_identity" {
  source   = "../modules/github-identity"
  for_each = local.environments

  name                = "${local.project}-${each.key}-apply"
  resource_group_name = azurerm_resource_group.state.name
  location            = var.location
  github_repository   = var.github_repository
  github_environment  = "azure-${each.key}"
  tags                = local.tags
}
