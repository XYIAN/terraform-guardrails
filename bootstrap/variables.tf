variable "region" {
  description = "AWS region of the state bucket."
  type        = string
  default     = "us-west-2"
  nullable    = false
}

variable "github_repository" {
  description = "This repository, as it appears in the token: owner@owner-id/repository@repository-id."
  type        = string
  nullable    = false
}
