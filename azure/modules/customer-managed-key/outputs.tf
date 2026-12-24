output "encryption_key" {
  description = "Key without a version, so that storage follows its rotation, and the identity that may use it."
  value = {
    id          = azurerm_key_vault_key.this.versionless_id
    identity_id = azurerm_user_assigned_identity.this.id
  }

  # Storage cannot use the key before the identity has its role.
  depends_on = [azurerm_role_assignment.use_key]
}
