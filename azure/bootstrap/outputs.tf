output "state_storage_account_name" {
  description = "Storage account for the state. Set it as AZURE_STATE_ACCOUNT in the GitHub repository."
  value       = module.state_storage.name
}

output "plan_client_ids" {
  description = "Identities that can only read, by environment. Set them as AZURE_CLIENT_ID in the GitHub environments azure-dev-plan and azure-prod-plan."
  value       = { for environment, identity in module.plan_identity : environment => identity.client_id }
}

output "apply_client_ids" {
  description = "Identities that can change an environment. Set them as AZURE_CLIENT_ID in the GitHub environments azure-dev and azure-prod."
  value       = { for environment, identity in module.apply_identity : environment => identity.client_id }
}
