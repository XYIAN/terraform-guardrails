output "id" {
  description = "Id of the storage account."
  value       = azurerm_storage_account.this.id
}

output "name" {
  description = "Name of the storage account."
  value       = azurerm_storage_account.this.name
}

output "public_network_access" {
  description = "Whether the account answers outside private networks."
  value       = azurerm_storage_account.this.public_network_access
}

output "container_ids" {
  description = "Ids of the containers by name, to give roles on one container."
  value       = { for name, container in azurerm_storage_container.this : name => container.id }
}

output "container_urls" {
  description = "Addresses of the containers by name."
  value       = { for name, container in azurerm_storage_container.this : name => container.url }
}

output "container_names" {
  description = "Names of the containers."
  value       = toset(keys(azurerm_storage_container.this))
}
