locals {
  deploy_boundary_names = { for environment in local.environments : environment => "${local.project}-${environment}-deploy-boundary" }
  deploy_boundary_arns  = { for environment, name in local.deploy_boundary_names : environment => "arn:aws:iam::${local.account_id}:policy/${name}" }

  site_bucket_arns  = { for environment in local.environments : environment => "arn:aws:s3:::${local.project}-${environment}-site-${local.account_id}" }
  deploy_role_arns  = { for environment in local.environments : environment => "arn:aws:iam::${local.account_id}:role/${local.project}-${environment}-deploy" }
  distribution_arns = "arn:aws:cloudfront::${local.account_id}:distribution/*"

  read_statements = {
    for environment in local.environments : environment => [
      {
        sid       = "ReadSiteBucket"
        actions   = ["s3:GetBucket*", "s3:GetEncryptionConfiguration", "s3:GetLifecycleConfiguration", "s3:GetAccelerateConfiguration", "s3:GetReplicationConfiguration", "s3:ListBucket"]
        resources = [local.site_bucket_arns[environment]]
      },
      {
        sid       = "ReadDeployRole"
        actions   = ["iam:GetRole", "iam:GetRolePolicy", "iam:ListRolePolicies", "iam:ListAttachedRolePolicies"]
        resources = [local.deploy_role_arns[environment]]
      },
      {
        # CloudFront lists and its managed policies cannot be limited to one distribution.
        sid       = "ReadCloudFront"
        actions   = ["cloudfront:Get*", "cloudfront:List*"]
        resources = ["*"]
      },
      {
        # Without this, S3 answers 403 instead of 404 while there is no state yet. It shows file
        # names only.
        sid       = "ListState"
        actions   = ["s3:ListBucket"]
        resources = [module.state_bucket.arn]
      },
    ]
  }

  plan_statements = {
    for environment in local.environments : environment => concat(local.read_statements[environment], [
      {
        sid       = "StateRead"
        actions   = ["s3:GetObject"]
        resources = ["${module.state_bucket.arn}/${environment}/terraform.tfstate"]
      },
      {
        sid       = "DecryptState"
        actions   = ["kms:Decrypt"]
        resources = [aws_kms_key.state.arn]
      },
    ])
  }

  apply_statements = {
    for environment in local.environments : environment => concat(local.read_statements[environment], [
      {
        sid       = "StateWrite"
        actions   = ["s3:GetObject", "s3:PutObject"]
        resources = ["${module.state_bucket.arn}/${environment}/terraform.tfstate"]
      },
      {
        sid       = "StateLock"
        actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        resources = ["${module.state_bucket.arn}/${environment}/terraform.tfstate.tflock"]
      },
      {
        sid       = "UseStateKey"
        actions   = ["kms:Encrypt", "kms:Decrypt", "kms:GenerateDataKey"]
        resources = [aws_kms_key.state.arn]
      },
      {
        sid       = "ChangeSiteBucket"
        actions   = ["s3:CreateBucket", "s3:PutBucket*", "s3:PutEncryptionConfiguration", "s3:PutLifecycleConfiguration"]
        resources = [local.site_bucket_arns[environment]]
      },
      {
        # AWS cannot limit these two to a name.
        sid       = "CreateDistribution"
        actions   = ["cloudfront:CreateDistribution", "cloudfront:CreateOriginAccessControl"]
        resources = ["*"]
      },
      {
        sid        = "ChangeOwnDistribution"
        actions    = ["cloudfront:UpdateDistribution"]
        resources  = [local.distribution_arns]
        conditions = { StringEquals = { "aws:ResourceTag/Environment" = environment } }
      },
      {
        # A new distribution has no tag yet, so a missing tag passes and a wrong one does not.
        sid       = "TagOwnDistribution"
        actions   = ["cloudfront:TagResource"]
        resources = [local.distribution_arns]
        conditions = {
          StringEqualsIfExists = {
            "aws:RequestTag/Environment"  = environment
            "aws:ResourceTag/Environment" = environment
          }
        }
      },
      {
        sid        = "CreateBoundedDeployRole"
        actions    = ["iam:CreateRole", "iam:PutRolePolicy"]
        resources  = [local.deploy_role_arns[environment]]
        conditions = { StringEquals = { "iam:PermissionsBoundary" = local.deploy_boundary_arns[environment] } }
      },
      {
        sid       = "ChangeDeployRole"
        actions   = ["iam:TagRole", "iam:UpdateAssumeRolePolicy", "iam:UpdateRole"]
        resources = [local.deploy_role_arns[environment]]
      },
    ])
  }
}

resource "aws_iam_policy" "deploy_boundary" {
  for_each = local.environments

  name        = local.deploy_boundary_names[each.key]
  description = "The most that a role made for ${each.key} can ever do"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ChangePages"
        Effect   = "Allow"
        Action   = ["s3:ListBucket", "s3:PutObject", "s3:DeleteObject"]
        Resource = [local.site_bucket_arns[each.key], "${local.site_bucket_arns[each.key]}/*"]
      },
      {
        Sid       = "ClearCache"
        Effect    = "Allow"
        Action    = ["cloudfront:CreateInvalidation"]
        Resource  = [local.distribution_arns]
        Condition = { StringEquals = { "aws:ResourceTag/Environment" = each.key } }
      },
    ]
  })
}
