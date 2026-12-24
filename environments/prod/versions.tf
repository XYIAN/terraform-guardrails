terraform {
  required_version = ">= 1.14.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
    }
  }

  # The bucket and key come from a file that is not committed. See docs/runbook.md.
  backend "s3" {
    encrypt      = true
    use_lockfile = true
  }
}
