# Rules for Azure.
package terraform

accepted_roles := {
	"Key Vault Crypto Service Encryption User",
	"Key Vault Reader",
	"Reader",
	"Storage Blob Data Contributor",
	"Storage Blob Data Reader",
	"guardrails-state-writer",
}

# This role can give other roles, so it needs the condition below.
limited_role := "guardrails-deployer"

# Runners of GitHub must reach the state, and have no fixed address.
open_accounts := {"module.state_storage.azurerm_storage_account.this"}

written contains change if {
	some change in changes
	some action in ["create", "update"]
	action in change.change.actions
}

deny contains sprintf("%s: the account must refuse account keys.", [account.address]) if {
	some account in written
	account.type == "azurerm_storage_account"
	object.get(account.change.after, "shared_access_key_enabled", true) != false
}

deny contains sprintf("%s: the account must refuse public files.", [account.address]) if {
	some account in written
	account.type == "azurerm_storage_account"
	object.get(account.change.after, "allow_nested_items_to_be_public", true) != false
}

deny contains sprintf("%s: the account must require HTTPS.", [account.address]) if {
	some account in written
	account.type == "azurerm_storage_account"
	object.get(account.change.after, "https_traffic_only_enabled", false) != true
}

deny contains sprintf("%s: the account must require TLS 1.2.", [account.address]) if {
	some account in written
	account.type == "azurerm_storage_account"
	object.get(account.change.after, "min_tls_version", "") != "TLS1_2"
}

deny contains sprintf("%s: the account must refuse requests from the internet.", [account.address]) if {
	some account in written
	account.type == "azurerm_storage_account"
	object.get(account.change.after, "public_network_access", "Enabled") != "Disabled"
	not account.address in open_accounts
}

deny contains sprintf("%s: the account must keep old versions and deleted files for a week or more.", [account.address]) if {
	some account in written
	account.type == "azurerm_storage_account"
	not keeps_old_files(account.change.after)
}

keeps_old_files(account) if {
	some files in account.blob_properties
	files.versioning_enabled == true
	some for_files in files.delete_retention_policy
	for_files.days >= 7
	object.get(for_files, "permanent_delete_enabled", false) != true
	some for_containers in files.container_delete_retention_policy
	for_containers.days >= 7
}

deny contains sprintf("%s: the vault needs %s.", [vault.address, setting]) if {
	some vault in written
	vault.type == "azurerm_key_vault"
	some setting in ["purge_protection_enabled", "rbac_authorization_enabled"]
	object.get(vault.change.after, setting, false) != true
}

deny contains sprintf("%s: a role must name what it allows. Only */read may be wide.", [role.address]) if {
	some role in written
	role.type == "azurerm_role_definition"
	some permissions in role.change.after.permissions
	some kind in ["actions", "data_actions"]
	some action in permissions[kind]
	contains(action, "*")
	not action == "*/read"
}

deny contains sprintf("%s: the role is not one that was read and accepted by name, or it lacks its condition.", [assignment.address]) if {
	some assignment in written
	assignment.type == "azurerm_role_assignment"
	not object.get(assignment.change.after, "role_definition_name", "") in accepted_roles
	not limits_roles(assignment.change.after)
}

deny contains sprintf("%s: a role must stay inside one resource group.", [assignment.address]) if {
	some assignment in written
	assignment.type == "azurerm_role_assignment"
	scope := assignment.change.after.scope
	not contains(lower(scope), "/resourcegroups/")
}

deny contains sprintf("%s: GitHub must be trusted for one environment only.", [credential.address]) if {
	some credential in written
	credential.type == "azurerm_federated_identity_credential"
	not trusts_one_github_environment(credential.change.after)
}

trusts_one_github_environment(credential) if {
	credential.issuer == "https://token.actions.githubusercontent.com"
	regex.match(`^repo:[^:*]+:environment:[A-Za-z0-9-]+$`, credential.subject)
}

unchecked contains sprintf("%s: scope is not known yet.", [change.address]) if {
	some change in changes
	change.type == "azurerm_role_assignment"
	change.change.after_unknown.scope == true
}

unchecked contains sprintf("%s: permissions are not known yet.", [change.address]) if {
	some change in changes
	change.type == "azurerm_role_definition"
	walk(change.change.after_unknown.permissions, [_, true])
}

# The identity may give away two roles, to services only. See azure/bootstrap/permissions.tf.
only_condition := `((!(ActionMatches{'Microsoft.Authorization/roleAssignments/write'}))
	OR (@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {ba92f5b4-2d11-453d-a403-e96b0029c9fe, e147488a-f6f5-4113-8e2d-b22465e65bf6}
	AND @Request[Microsoft.Authorization/roleAssignments:PrincipalType] ForAnyOfAnyValues:StringEqualsIgnoreCase {'ServicePrincipal'}))`

limits_roles(assignment) if {
	assignment.role_definition_name == limited_role
	without_spaces(assignment.condition) == without_spaces(only_condition)
}

without_spaces(text) := regex.replace(text, `\s`, "")
