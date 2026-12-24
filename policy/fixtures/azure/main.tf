# Everything here is wrong on purpose. The policies must refuse it.

terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.16"
    }
  }
}

resource "azurerm_storage_account" "open" {
  name                            = "insecureexample"
  resource_group_name             = "insecure"
  location                        = "westus2"
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  allow_nested_items_to_be_public = true
}

resource "azurerm_role_assignment" "admin" {
  scope                = "/subscriptions/00000000-0000-0000-0000-000000000001"
  role_definition_name = "Owner"
  principal_id         = "00000000-0000-0000-0000-000000000004"
}

resource "azurerm_federated_identity_credential" "any_pull_request" {
  name                      = "insecure-example"
  user_assigned_identity_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/insecure/providers/Microsoft.ManagedIdentity/userAssignedIdentities/example"
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = "https://token.actions.githubusercontent.com"
  subject                   = "repo:XYIAN/terraform-guardrails:pull_request"
}
