output "storage_account_name" {
  description = "Name of the storage account."
  value       = module.document_store.storage_account_name
}

output "documents_url" {
  description = "Address of the documents, inside the network."
  value       = module.document_store.documents_url
}

output "network_id" {
  description = "Network that can reach the documents."
  value       = module.document_store.network_id
}

output "application_identity_id" {
  description = "Identity for the application."
  value       = module.document_store.application_identity_id
}
