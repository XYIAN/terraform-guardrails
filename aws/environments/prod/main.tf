provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project     = local.project
      Environment = local.environment
      ManagedBy   = "terraform"
    }
  }
}

data "aws_caller_identity" "current" {}

locals {
  project     = "guardrails"
  environment = "prod"
  prefix      = "${local.project}-${local.environment}"
  account_id  = data.aws_caller_identity.current.account_id
  bucket_name = "${local.prefix}-site-${local.account_id}"

  deploy_statements = [
    {
      sid       = "ListPages"
      actions   = ["s3:ListBucket"]
      resources = [module.site.bucket_arn]
    },
    {
      sid       = "ChangePages"
      actions   = ["s3:PutObject", "s3:DeleteObject"]
      resources = ["${module.site.bucket_arn}/*"]
    },
    {
      sid       = "ClearCache"
      actions   = ["cloudfront:CreateInvalidation"]
      resources = [module.site.distribution_arn]
    },
  ]
}

module "site" {
  source = "../../modules/static-site"

  bucket_name                        = local.bucket_name
  price_class                        = "PriceClass_All"
  noncurrent_version_expiration_days = 90
}

module "deploy_role" {
  source = "../../modules/github-oidc-role"

  name                     = "${local.prefix}-deploy"
  oidc_provider_arn        = "arn:aws:iam::${local.account_id}:oidc-provider/token.actions.githubusercontent.com"
  github_repository        = var.site_repository
  github_environment       = local.environment
  permissions_boundary_arn = "arn:aws:iam::${local.account_id}:policy/${local.project}-deploy-boundary"
  policy_statements        = local.deploy_statements
}
