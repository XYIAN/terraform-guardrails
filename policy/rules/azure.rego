# Rules for Azure.
package terraform

accepted_roles := {
	"Key Vault Crypto Service Encryption User",
	"Key Vault Reader",
	"Reader",
	"Storage Blob Data Contributor",
	"Storage Blob Data Reader",
}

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

deny contains sprintf("%s: the role is not one that was read and accepted, and no condition limits it.", [assignment.address]) if {
	some assignment in written
	assignment.type == "azurerm_role_assignment"
	not object.get(assignment.change.after, "role_definition_name", "") in accepted_roles
	not limits_roles(assignment.change.after)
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

unchecked contains sprintf("%s: %s is not known yet.", [change.address, attribute]) if {
	some change in changes
	change.type == "azurerm_role_assignment"
	some attribute in ["role_definition_id", "scope"]
	change.change.after_unknown[attribute] == true
	not known_role(change, attribute)
}

# With a built-in role, Azure fills in the id after the change.
known_role(change, "role_definition_id") if change.change.after.role_definition_name in accepted_roles

limits_roles(assignment) if contains(assignment.condition, "roleAssignments:RoleDefinitionId]")
