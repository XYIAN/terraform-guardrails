locals {
  plan_roles = {
    for pair in flatten([
      for environment in local.environments : [
        { environment = environment, role = "Reader", scope = azurerm_resource_group.environment[environment].id },
        { environment = environment, role = "Key Vault Reader", scope = azurerm_resource_group.environment[environment].id },
        { environment = environment, role = "Storage Blob Data Reader", scope = module.state_storage.container_ids[environment] },
      ]
    ]) : "${pair.environment} ${pair.role}" => pair
  }

  # Ids of built-in roles are the same in every tenant.
  blob_data_contributor = "ba92f5b4-2d11-453d-a403-e96b0029c9fe"
  key_encryption_user   = "e147488a-f6f5-4113-8e2d-b22465e65bf6"
}

resource "azurerm_role_assignment" "plan" {
  for_each = local.plan_roles

  scope                = each.value.scope
  role_definition_name = each.value.role
  principal_id         = module.plan_identity[each.value.environment].principal_id
  principal_type       = "ServicePrincipal"
}

# The built-in role that can write files can also delete them, and the container with them.
resource "azurerm_role_definition" "state_writer" {
  name        = "${local.project}-state-writer"
  scope       = local.subscription_id
  description = "Reads, locks and writes a Terraform state. Deletes nothing."

  permissions {
    data_actions = [
      "Microsoft.Storage/storageAccounts/blobServices/containers/blobs/add/action",
      "Microsoft.Storage/storageAccounts/blobServices/containers/blobs/read",
      "Microsoft.Storage/storageAccounts/blobServices/containers/blobs/write",
    ]
  }
}

resource "azurerm_role_assignment" "state" {
  for_each = local.environments

  scope                = module.state_storage.container_ids[each.key]
  role_definition_name = azurerm_role_definition.state_writer.name
  principal_id         = module.apply_identity[each.key].principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_definition" "deployer" {
  name        = "${local.project}-deployer"
  scope       = local.subscription_id
  description = "Creates and changes a document store. Deletes nothing."

  permissions {
    actions = [
      "*/read",
      "Microsoft.Authorization/roleAssignments/write",
      "Microsoft.KeyVault/vaults/write",
      "Microsoft.ManagedIdentity/userAssignedIdentities/assign/action",
      "Microsoft.ManagedIdentity/userAssignedIdentities/write",
      "Microsoft.Network/privateDnsZones/join/action",
      "Microsoft.Network/privateDnsZones/virtualNetworkLinks/write",
      "Microsoft.Network/privateDnsZones/write",
      "Microsoft.Network/privateEndpoints/privateDnsZoneGroups/write",
      "Microsoft.Network/privateEndpoints/write",
      "Microsoft.Network/virtualNetworks/join/action",
      "Microsoft.Network/virtualNetworks/subnets/join/action",
      "Microsoft.Network/virtualNetworks/subnets/write",
      "Microsoft.Network/virtualNetworks/write",
      "Microsoft.Storage/storageAccounts/blobServices/containers/write",
      "Microsoft.Storage/storageAccounts/blobServices/write",
      "Microsoft.Storage/storageAccounts/managementPolicies/write",
      "Microsoft.Storage/storageAccounts/PrivateEndpointConnectionsApproval/action",
      "Microsoft.Storage/storageAccounts/write",
    ]

    data_actions = [
      "Microsoft.KeyVault/vaults/keyrotationpolicies/read",
      "Microsoft.KeyVault/vaults/keyrotationpolicies/write",
      "Microsoft.KeyVault/vaults/keys/create/action",
      "Microsoft.KeyVault/vaults/keys/read",
      "Microsoft.KeyVault/vaults/keys/update/action",
    ]
  }
}

resource "azurerm_role_assignment" "deployer" {
  for_each = local.environments

  scope              = azurerm_resource_group.environment[each.key].id
  role_definition_id = azurerm_role_definition.deployer.role_definition_resource_id
  principal_id       = module.apply_identity[each.key].principal_id
  principal_type     = "ServicePrincipal"

  # Whoever can give roles can give themselves any role. This leaves the two that a document store
  # needs.
  condition_version = "2.0"
  condition         = <<-EOT
    (
      (
        !(ActionMatches{'Microsoft.Authorization/roleAssignments/write'})
      )
      OR
      (
        @Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${local.blob_data_contributor}, ${local.key_encryption_user}}
        AND
        @Request[Microsoft.Authorization/roleAssignments:PrincipalType] ForAnyOfAnyValues:StringEqualsIgnoreCase {'ServicePrincipal'}
      )
    )
  EOT
}
