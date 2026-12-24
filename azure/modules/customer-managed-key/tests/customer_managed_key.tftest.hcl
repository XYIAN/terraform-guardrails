mock_provider "azurerm" {
  source          = "../../tests/mocks"
  override_during = plan
}

variables {
  name                = "example-key"
  resource_group_name = "example"
  location            = "westus2"
  tenant_id           = "00000000-0000-0000-0000-000000000002"
}

run "keeps_deleted_keys_and_leaves_access_to_roles" {
  command = plan

  assert {
    condition     = azurerm_key_vault.this.purge_protection_enabled && azurerm_key_vault.this.soft_delete_retention_days == 90
    error_message = "A deleted key must be restorable, or the data is lost."
  }

  assert {
    condition     = azurerm_key_vault.this.rbac_authorization_enabled
    error_message = "Access must come from roles."
  }
}

run "rotates_the_key_every_year" {
  command = plan

  assert {
    condition     = one(one(azurerm_key_vault_key.this.rotation_policy).automatic).time_after_creation == "P365D"
    error_message = "The key must rotate."
  }
}

run "lets_one_identity_use_the_key_and_nothing_else" {
  command = plan

  assert {
    condition = (
      azurerm_role_assignment.use_key.role_definition_name == "Key Vault Crypto Service Encryption User" &&
      azurerm_role_assignment.use_key.scope == azurerm_key_vault_key.this.resource_versionless_id &&
      azurerm_role_assignment.use_key.principal_id == azurerm_user_assigned_identity.this.principal_id
    )
    error_message = "The identity may only use this key."
  }
}

run "refuses_a_name_that_azure_refuses" {
  command = plan

  variables {
    name = "this-name-is-far-too-long-for-a-vault"
  }

  expect_failures = [var.name]
}
