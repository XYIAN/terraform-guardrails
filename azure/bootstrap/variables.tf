variable "location" {
  description = "Azure region."
  type        = string
  default     = "westus2"
  nullable    = false
}

variable "github_repository" {
  description = "This repository, as it appears in the token: owner@owner-id/repository@repository-id."
  type        = string
  nullable    = false
}
