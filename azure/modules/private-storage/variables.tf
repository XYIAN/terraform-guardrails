variable "name" {
  description = "Name of the storage account. Names are shared by all Azure customers."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[a-z0-9]{3,24}$", var.name))
    error_message = "Use 3 to 24 lower-case letters and digits."
  }
}

variable "containers" {
  description = "Containers to create."
  type        = set(string)
  nullable    = false
}

variable "encryption_key" {
  description = "Key that encrypts the files, without its version, and the identity that may use it."
  type = object({
    id          = string
    identity_id = string
  })
  nullable = false

  validation {
    condition     = can(regex("^https://[^/]+/keys/[^/]+$", var.encryption_key.id))
    error_message = "Give the id of the key without its version. With a version, the account ignores rotation."
  }
}

variable "open_to_internet" {
  description = "Whether the account answers outside private networks. Requests still need an identity with a role."
  type        = bool
  default     = false
  nullable    = false
}

variable "replication_type" {
  description = "How many copies Azure keeps: LRS in one building, ZRS in three zones, GZRS in a second region as well."
  type        = string
  default     = "ZRS"
  nullable    = false

  validation {
    condition     = contains(["LRS", "ZRS", "GZRS"], var.replication_type)
    error_message = "Use LRS, ZRS or GZRS."
  }
}

variable "retention_days" {
  description = "How many days a deleted or replaced file can still be restored, at least."
  type        = number
  default     = 30
  nullable    = false

  validation {
    condition     = var.retention_days >= 1 && var.retention_days <= 365
    error_message = "Azure keeps deleted files for 1 to 365 days."
  }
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
