mock_provider "azurerm" {
  source          = "../tests/mocks"
  override_during = plan
}

variables {
  github_repository = "XYIAN@1/terraform-guardrails@2"
}

run "trusts_each_identity_to_one_github_environment" {
  command = plan

  assert {
    condition = { for name, identity in module.plan_identity : name => identity.subject } == {
      dev  = "repo:XYIAN@1/terraform-guardrails@2:environment:azure-dev-plan"
      prod = "repo:XYIAN@1/terraform-guardrails@2:environment:azure-prod-plan"
    }
    error_message = "Only the plan environments may use the plan identities."
  }

  assert {
    condition = { for name, identity in module.apply_identity : name => identity.subject } == {
      dev  = "repo:XYIAN@1/terraform-guardrails@2:environment:azure-dev"
      prod = "repo:XYIAN@1/terraform-guardrails@2:environment:azure-prod"
    }
    error_message = "Only the environments that a person must approve may use the apply identities."
  }
}

run "gives_the_plan_identity_no_way_to_change_anything" {
  command = plan

  assert {
    condition     = toset([for assignment in local.plan_roles : assignment.role]) == toset(["Reader", "Key Vault Reader", "Storage Blob Data Reader"])
    error_message = "An identity that plans may only read."
  }
}

run "gives_the_apply_identity_no_way_to_delete" {
  command = plan

  assert {
    condition = alltrue([
      for action in setunion(
        one(azurerm_role_definition.deployer.permissions).actions,
        one(azurerm_role_definition.deployer.permissions).data_actions,
        one(azurerm_role_definition.state_writer.permissions).data_actions,
      ) : !strcontains(lower(action), "delete") && !strcontains(lower(action), "purge") && !endswith(action, "/*")
    ])
    error_message = "The roles must name their actions, and none may delete."
  }

  assert {
    condition     = try(length(one(azurerm_role_definition.state_writer.permissions).actions), 0) == 0
    error_message = "Whoever writes a state may not change the account that holds it."
  }

  assert {
    condition     = alltrue([for assignment in values(azurerm_role_assignment.state) : assignment.role_definition_name == azurerm_role_definition.state_writer.name])
    error_message = "The state must be written with the role that cannot delete."
  }
}

run "limits_which_rights_the_apply_identity_can_give_away" {
  command = plan

  assert {
    condition = alltrue([
      for assignment in values(azurerm_role_assignment.deployer) :
      assignment.condition_version == "2.0" &&
      strcontains(assignment.condition, "RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {ba92f5b4-2d11-453d-a403-e96b0029c9fe, e147488a-f6f5-4113-8e2d-b22465e65bf6}") &&
      strcontains(assignment.condition, "PrincipalType] ForAnyOfAnyValues:StringEqualsIgnoreCase {'ServicePrincipal'}")
    ])
    error_message = "It may only let services use the documents and the key."
  }
}

run "protects_the_state" {
  command = plan

  assert {
    condition     = azurerm_management_lock.state.lock_level == "CanNotDelete"
    error_message = "Nobody may delete the storage account of the state by accident."
  }

  assert {
    condition     = module.state_storage.container_names == toset(["bootstrap", "dev", "prod"])
    error_message = "Each state needs its own container, because access is given per container."
  }
}
