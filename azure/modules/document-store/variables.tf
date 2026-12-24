variable "name" {
  description = "Start of every name in this module."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,16}$", var.name))
    error_message = "Use 2 to 17 lower-case letters, digits and hyphens. Azure allows 24, and the suffix needs 7."
  }
}

variable "suffix" {
  description = "Six characters that make names unique among all Azure customers."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[a-z0-9]{6}$", var.suffix))
    error_message = "Use six lower-case letters or digits."
  }
}

variable "tenant_id" {
  description = "Entra ID tenant whose identities may use the documents."
  type        = string
  nullable    = false
}

variable "address_space" {
  description = "Private addresses of the network."
  type        = string
  default     = "10.0.0.0/24"
  nullable    = false

  validation {
    condition     = can(cidrsubnet(var.address_space, 4, 0)) && can(regex("/(1[6-9]|2[0-4])$", var.address_space))
    error_message = "Give a range between /16 and /24."
  }
}

variable "replication_type" {
  description = "How many copies Azure keeps: LRS, ZRS or GZRS."
  type        = string
  default     = "ZRS"
  nullable    = false
}

variable "retention_days" {
  description = "How long a deleted document can still be restored."
  type        = number
  default     = 30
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
