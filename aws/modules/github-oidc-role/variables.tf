variable "name" {
  description = "Name of the role."
  type        = string
  nullable    = false
}

variable "oidc_provider_arn" {
  description = "ARN of the account's identity provider for GitHub Actions."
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
  description = "GitHub environment whose jobs may use the role. Its protection rules decide who can start them."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[A-Za-z0-9-]+$", var.github_environment))
    error_message = "Name one environment, without wildcards."
  }
}

variable "permissions_boundary_arn" {
  description = "Policy that limits the role whatever its own policy says."
  type        = string
  default     = null
}

variable "policy_statements" {
  description = "What the role may do."
  type = list(object({
    sid        = string
    actions    = list(string)
    resources  = list(string)
    conditions = optional(map(map(string)))
  }))
  nullable = false

  validation {
    condition     = alltrue([for statement in var.policy_statements : !contains(statement.actions, "*")])
    error_message = "Name the actions. A single * allows everything."
  }
}
