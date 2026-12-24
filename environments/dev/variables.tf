variable "region" {
  description = "AWS region of the bucket."
  type        = string
  default     = "us-west-2"
  nullable    = false
}

variable "site_repository" {
  description = "GitHub repository that publishes the pages, as it appears in the token: owner@owner-id/repository@repository-id."
  type        = string
  nullable    = false
}
