output "storage_account_name" {
  description = "Name of the storage account."
  value       = module.storage.name
}

output "documents_url" {
  description = "Address of the documents, inside the network."
  value       = module.storage.container_urls["documents"]
}

output "network_id" {
  description = "Network that can reach the documents. The application belongs here."
  value       = azurerm_virtual_network.this.id
}

output "application_identity_id" {
  description = "Identity for the application. It may read and write the documents."
  value       = azurerm_user_assigned_identity.application.id
}

output "replication_type" {
  description = "How many copies Azure keeps."
  value       = var.replication_type
}

output "retention_days" {
  description = "How long a deleted document can still be restored."
  value       = var.retention_days
}
