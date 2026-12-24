mock_provider "azurerm" {
  source          = "../../tests/mocks"
  override_during = plan
}

variables {
  name                = "example-dev"
  suffix              = "abc123"
  resource_group_name = "example"
  location            = "westus2"
  tenant_id           = "00000000-0000-0000-0000-000000000002"
}

run "is_reached_through_a_private_address_only" {
  command = plan

  assert {
    condition     = module.storage.public_network_access == "Disabled"
    error_message = "The account must be closed to the internet."
  }

  assert {
    condition = (
      one(azurerm_private_endpoint.blob.private_service_connection).private_connection_resource_id == module.storage.id &&
      one(azurerm_private_endpoint.blob.private_service_connection).subresource_names == tolist(["blob"])
    )
    error_message = "The endpoint must lead to the files of this account."
  }

  assert {
    condition     = azurerm_private_dns_zone.blob.name == "privatelink.blob.core.windows.net"
    error_message = "Azure only finds the private address in a zone with this name."
  }
}

run "lets_the_application_use_one_container" {
  command = plan

  assert {
    condition = (
      azurerm_role_assignment.application.role_definition_name == "Storage Blob Data Contributor" &&
      azurerm_role_assignment.application.scope == module.storage.container_ids["documents"] &&
      azurerm_role_assignment.application.principal_id == azurerm_user_assigned_identity.application.principal_id
    )
    error_message = "The application may only use its own container."
  }
}
