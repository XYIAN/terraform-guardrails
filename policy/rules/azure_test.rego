package terraform_test

import data.terraform

private_account := {
	"blob_properties": [{"versioning_enabled": true, "delete_retention_policy": [{"days": 7}], "container_delete_retention_policy": [{"days": 7}]}],
	"public_network_access": "Disabled",
	"allow_nested_items_to_be_public": false,
	"https_traffic_only_enabled": true,
	"min_tls_version": "TLS1_2",
	"shared_access_key_enabled": false,
}

blob_setting(change) := {"blob_properties": [object.union(private_account.blob_properties[0], change)]}

test_allows_a_storage_account_without_keys_or_public_files if {
	count(terraform.deny) == 0 with input as plan([resource("azurerm_storage_account", {"after": private_account})])
}

test_refuses_a_weaker_storage_account if {
	every weakness in [
		{"allow_nested_items_to_be_public": true},
		{"https_traffic_only_enabled": false},
		{"min_tls_version": "TLS1_0"},
		{"shared_access_key_enabled": true},
		{"public_network_access": "Enabled"},
		{"blob_properties": []},
		blob_setting({"versioning_enabled": false}),
		blob_setting({"delete_retention_policy": []}),
		blob_setting({"delete_retention_policy": [{"days": 1}]}),
		blob_setting({"delete_retention_policy": [{"days": 7, "permanent_delete_enabled": true}]}),
		blob_setting({"container_delete_retention_policy": []}),
		blob_setting({"container_delete_retention_policy": [{"days": 1}]}),
	] {
		account := resource("azurerm_storage_account", {"after": object.union(private_account, weakness)})
		count(terraform.deny) == 1 with input as plan([account])
	}
	count(terraform.deny) == 6 with input as plan([resource("azurerm_storage_account", {})])
}

test_allows_only_the_state_to_be_reached_from_the_internet if {
	open := {"after": object.union(private_account, {"public_network_access": "Enabled"})}
	state := object.union(resource("azurerm_storage_account", open), {"address": "module.state_storage.azurerm_storage_account.this"})
	count(terraform.deny) == 0 with input as plan([state])
}

test_refuses_a_key_vault_that_can_lose_keys if {
	good := {"purge_protection_enabled": true, "rbac_authorization_enabled": true}
	count(terraform.deny) == 0 with input as plan([resource("azurerm_key_vault", {"after": good})])
	every setting in object.keys(good) {
		vault := resource("azurerm_key_vault", {"after": object.union(good, {setting: false})})
		count(terraform.deny) == 1 with input as plan([vault])
	}
}

test_refuses_roles_that_allow_too_much if {
	every permissions in [
		{"actions": ["*"]},
		{"actions": ["Microsoft.Storage/*"]},
		{"actions": ["*/write"]},
		{"actions": [], "data_actions": ["*"]},
	] {
		role := resource("azurerm_role_definition", {"after": {"permissions": [permissions]}})
		count(terraform.deny) == 1 with input as plan([role])
	}
	narrow := {"actions": ["*/read", "Microsoft.Storage/storageAccounts/write"], "data_actions": null}
	count(terraform.deny) == 0 with input as plan([resource("azurerm_role_definition", {"after": {"permissions": [narrow]}})])
}

group := "/subscriptions/s/resourceGroups/g"

assignment(after) := resource("azurerm_role_assignment", {"after": object.union({"scope": group}, after)})

limit := `((!(ActionMatches{'Microsoft.Authorization/roleAssignments/write'}))
	OR (@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {ba92f5b4-2d11-453d-a403-e96b0029c9fe, e147488a-f6f5-4113-8e2d-b22465e65bf6}
	AND @Request[Microsoft.Authorization/roleAssignments:PrincipalType] ForAnyOfAnyValues:StringEqualsIgnoreCase {'ServicePrincipal'}))`

test_allows_only_the_built_in_roles_that_were_read if {
	every role in ["Reader", "Storage Blob Data Contributor", "Key Vault Crypto Service Encryption User"] {
		count(terraform.deny) == 0 with input as plan([assignment({"role_definition_name": role})])
	}
	every role in ["Owner", "Contributor", "User Access Administrator", "Storage Account Contributor"] {
		count(terraform.deny) == 1 with input as plan([assignment({"role_definition_name": role})])
	}
}

test_allows_the_role_that_can_give_roles_only_with_its_limit if {
	deployer := {"role_definition_name": "guardrails-deployer"}
	count(terraform.deny) == 0 with input as plan([assignment(object.union(deployer, {"condition": limit}))])
	count(terraform.deny) == 1 with input as plan([assignment(deployer)])
	every condition in [
		null,
		"x roleAssignments:RoleDefinitionId] x",
		sprintf("%s OR true", [limit]),
		replace(limit, "GuidEquals", "GuidNotEquals"),
	] {
		count(terraform.deny) == 1 with input as plan([assignment(object.union(deployer, {"condition": condition}))])
	}
}

test_refuses_any_other_role_even_with_the_limit if {
	owner := "/providers/Microsoft.Authorization/roleDefinitions/8e3af657-a8ff-443c-a75c-2fe8c4bcb635"
	every role in [
		{"role_definition_name": "Owner"},
		{"role_definition_name": "Key Vault Administrator"},
		{"role_definition_id": owner},
		{"role_definition_id": owner, "role_definition_name": null},
	] {
		count(terraform.deny) == 1 with input as plan([assignment(object.union(role, {"condition": limit}))])
	}
}

test_refuses_a_role_for_more_than_one_resource_group if {
	every scope in ["/subscriptions/s", "/providers/Microsoft.Management/managementGroups/g"] {
		count(terraform.deny) == 1 with input as plan([assignment({"role_definition_name": "Reader", "scope": scope})])
	}
}

test_reports_a_role_definition_that_is_not_known_yet if {
	role := resource("azurerm_role_definition", {"after": {"permissions": [{}]}, "after_unknown": {"permissions": [{"actions": true}]}})
	count(terraform.unchecked) == 1 with input as plan([role])
}

test_refuses_wider_trust_from_azure_in_github if {
	good := {
		"issuer": "https://token.actions.githubusercontent.com",
		"subject": "repo:o@1/r@2:environment:prod",
		"audience": ["api://AzureADTokenExchange"],
	}
	count(terraform.deny) == 0 with input as plan([resource("azurerm_federated_identity_credential", {"after": good})])
	every weakness in [
		{"issuer": "https://example.com"},
		{"subject": "repo:o/r:pull_request"},
		{"subject": "repo:o/r:ref:refs/heads/main"},
	] {
		credential := resource("azurerm_federated_identity_credential", {"after": object.union(good, weakness)})
		count(terraform.deny) == 1 with input as plan([credential])
	}
}

test_reports_what_is_not_known_yet_about_an_accepted_role if {
	reader := {"role_definition_name": "Reader"}
	known := resource("azurerm_role_assignment", {"after": object.union(reader, {"scope": group}), "after_unknown": {"role_definition_id": true}})
	count(terraform.unchecked) == 0 with input as plan([known])
	anywhere := resource("azurerm_role_assignment", {"after": reader, "after_unknown": {"scope": true}})
	count(terraform.unchecked) == 1 with input as plan([anywhere])
	count(terraform.deny) == 0 with input as plan([anywhere])
}
