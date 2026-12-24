mock_provider "azurerm" {
  source          = "../../tests/mocks"
  override_during = plan
}

variables {
  name                = "examplestorage"
  resource_group_name = "example"
  location            = "westus2"
  containers          = ["documents"]
  encryption_key = {
    id          = "https://example.vault.azure.net/keys/storage"
    identity_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/mock/providers/Microsoft.ManagedIdentity/userAssignedIdentities/example"
  }
}

run "is_closed_to_the_internet_by_default" {
  command = plan

  assert {
    condition     = azurerm_storage_account.this.public_network_access == "Disabled"
    error_message = "Only private endpoints may reach the account."
  }
}

run "accepts_people_and_services_but_no_keys" {
  command = plan

  assert {
    condition = (
      !azurerm_storage_account.this.shared_access_key_enabled &&
      !azurerm_storage_account.this.local_user_enabled &&
      !azurerm_storage_account.this.allow_nested_items_to_be_public
    )
    error_message = "Every request must come from an identity in Entra ID."
  }

  assert {
    condition     = azurerm_storage_account.this.https_traffic_only_enabled && azurerm_storage_account.this.min_tls_version == "TLS1_2"
    error_message = "Requests must be encrypted."
  }
}

run "encrypts_with_the_given_key" {
  command = plan

  assert {
    condition     = one(azurerm_storage_account.this.customer_managed_key).key_vault_key_id == var.encryption_key.id
    error_message = "The account must use the key."
  }

  assert {
    condition     = azurerm_storage_account.this.infrastructure_encryption_enabled
    error_message = "Azure must encrypt the files a second time with a key of its own."
  }
}

run "can_restore_what_was_deleted" {
  command = plan

  assert {
    condition     = one(azurerm_storage_account.this.blob_properties).versioning_enabled
    error_message = "Old versions must be kept."
  }

  assert {
    condition     = one(one(azurerm_storage_account.this.blob_properties).delete_retention_policy).days == 30
    error_message = "Deleted files must be kept."
  }

  assert {
    condition     = one(one(one(azurerm_storage_management_policy.this.rule).actions).version).delete_after_days_since_creation == 30
    error_message = "Old versions must not be kept for ever."
  }
}

run "refuses_bad_input" {
  command = plan

  variables {
    name           = "Not-Allowed"
    retention_days = 0
    encryption_key = {
      id          = "https://example.vault.azure.net/keys/storage/0123456789abcdef0123456789abcdef"
      identity_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/mock/providers/Microsoft.ManagedIdentity/userAssignedIdentities/example"
    }
  }

  expect_failures = [var.name, var.retention_days, var.encryption_key]
}
