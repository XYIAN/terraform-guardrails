provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project     = local.project
      Environment = "shared"
      ManagedBy   = "terraform"
    }
  }
}

data "aws_caller_identity" "current" {}

locals {
  project      = "guardrails"
  environments = toset(["dev", "prod"])
  account_id   = data.aws_caller_identity.current.account_id
}

resource "aws_kms_key" "state" {
  description             = "Encrypts the Terraform state"
  enable_key_rotation     = true
  deletion_window_in_days = 30

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_kms_alias" "state" {
  name          = "alias/${local.project}-state"
  target_key_id = aws_kms_key.state.key_id
}

module "state_bucket" {
  source = "../modules/private-bucket"

  name                               = "${local.project}-state-${local.account_id}"
  kms_key_arn                        = aws_kms_key.state.arn
  noncurrent_version_expiration_days = 365
}

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

module "plan_role" {
  source   = "../modules/github-oidc-role"
  for_each = local.environments

  name               = "${local.project}-${each.key}-plan"
  oidc_provider_arn  = aws_iam_openid_connect_provider.github.arn
  github_repository  = var.github_repository
  github_environment = "aws-${each.key}-plan"
  policy_statements  = local.plan_statements[each.key]
}

module "apply_role" {
  source   = "../modules/github-oidc-role"
  for_each = local.environments

  name               = "${local.project}-${each.key}-apply"
  oidc_provider_arn  = aws_iam_openid_connect_provider.github.arn
  github_repository  = var.github_repository
  github_environment = "aws-${each.key}"
  policy_statements  = local.apply_statements[each.key]
}
