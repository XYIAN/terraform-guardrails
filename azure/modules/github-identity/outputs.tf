output "client_id" {
  description = "Id that the workflow signs in with."
  value       = azurerm_user_assigned_identity.this.client_id
}

output "principal_id" {
  description = "Id to give roles to."
  value       = azurerm_user_assigned_identity.this.principal_id
}

output "subject" {
  description = "Who may use the identity, as GitHub writes it in the token."
  value       = azurerm_federated_identity_credential.this.subject
}
