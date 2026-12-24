variable "name" {
  description = "Name of the key vault. Names are shared by all Azure customers."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,22}[a-z0-9]$", var.name))
    error_message = "Use 3 to 24 lower-case letters, digits and hyphens."
  }
}

variable "tenant_id" {
  description = "Entra ID tenant whose identities may use the vault."
  type        = string
  nullable    = false
}

variable "resource_group_name" {
  description = "Resource group for everything in this module."
  type        = string
  nullable    = false
}

variable "location" {
  description = "Azure region."
  type        = string
  nullable    = false
}

variable "tags" {
  description = "Tags for every resource that accepts them."
  type        = map(string)
  default     = {}
  nullable    = false
}
