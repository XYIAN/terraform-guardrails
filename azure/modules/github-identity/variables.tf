variable "name" {
  description = "Name of the identity."
  type        = string
  nullable    = false
}

variable "github_repository" {
  description = "Repository as it appears in the token: owner@owner-id/repository@repository-id, or owner/repository if it was created before GitHub added the ids."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[A-Za-z0-9-]+(@[0-9]+)?/[A-Za-z0-9._-]+(@[0-9]+)?$", var.github_repository))
    error_message = "Name one repository, without wildcards."
  }
}

variable "github_environment" {
  description = "GitHub environment whose jobs may use the identity. Its protection rules decide who can start them."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[A-Za-z0-9-]+$", var.github_environment))
    error_message = "Name one environment, without wildcards."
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
