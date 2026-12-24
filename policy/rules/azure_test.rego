package terraform_test

import data.terraform

private_account := {
	"allow_nested_items_to_be_public": false,
	"https_traffic_only_enabled": true,
	"min_tls_version": "TLS1_2",
	"shared_access_key_enabled": false,
}

test_allows_a_storage_account_without_keys_or_public_files if {
	count(terraform.deny) == 0 with input as plan([resource("azurerm_storage_account", {"after": private_account})])
}

test_refuses_a_weaker_storage_account if {
	every weakness in [
		{"allow_nested_items_to_be_public": true},
		{"https_traffic_only_enabled": false},
		{"min_tls_version": "TLS1_0"},
		{"shared_access_key_enabled": true},
	] {
		account := resource("azurerm_storage_account", {"after": object.union(private_account, weakness)})
		count(terraform.deny) == 1 with input as plan([account])
	}
	count(terraform.deny) == 4 with input as plan([resource("azurerm_storage_account", {})])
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

assignment(after) := resource("azurerm_role_assignment", {"after": after})

test_allows_only_the_built_in_roles_that_were_read if {
	every role in ["Reader", "Storage Blob Data Contributor", "Key Vault Crypto Service Encryption User"] {
		count(terraform.deny) == 0 with input as plan([assignment({"role_definition_name": role})])
	}
	every role in ["Owner", "Contributor", "User Access Administrator", "Storage Account Contributor"] {
		count(terraform.deny) == 1 with input as plan([assignment({"role_definition_name": role})])
	}
}

test_refuses_a_custom_role_without_a_condition if {
	id := "/subscriptions/s/providers/Microsoft.Authorization/roleDefinitions/r"
	count(terraform.deny) == 1 with input as plan([assignment({"role_definition_id": id, "role_definition_name": null})])
	count(terraform.deny) == 1 with input as plan([assignment({"role_definition_id": id, "condition": null})])
	count(terraform.deny) == 0 with input as plan([assignment({"role_definition_id": id, "condition": "x roleAssignments:RoleDefinitionId] x"})])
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

test_reports_a_role_that_is_not_known_yet if {
	unknown := resource("azurerm_role_assignment", {"after": {"condition": "roleAssignments:RoleDefinitionId]"}, "after_unknown": {"role_definition_id": true}})
	count(terraform.unchecked) == 1 with input as plan([unknown])
	count(terraform.deny) == 0 with input as plan([unknown])
}
