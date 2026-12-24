locals {
  deploy_boundary_name = "${local.project}-deploy-boundary"
  deploy_boundary_arn  = "arn:aws:iam::${local.account_id}:policy/${local.deploy_boundary_name}"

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
        sid        = "ListOwnState"
        actions    = ["s3:ListBucket"]
        resources  = [module.state_bucket.arn]
        conditions = { StringLike = { "s3:prefix" = "${environment}/*" } }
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
        sid = "ChangeDistribution"
        actions = [
          "cloudfront:CreateDistribution",
          "cloudfront:CreateOriginAccessControl",
          "cloudfront:TagResource",
          "cloudfront:UpdateDistribution",
          "cloudfront:UpdateOriginAccessControl",
        ]
        resources = [local.distribution_arns, "arn:aws:cloudfront::${local.account_id}:origin-access-control/*"]
      },
      {
        sid        = "CreateBoundedDeployRole"
        actions    = ["iam:CreateRole", "iam:PutRolePolicy"]
        resources  = [local.deploy_role_arns[environment]]
        conditions = { StringEquals = { "iam:PermissionsBoundary" = local.deploy_boundary_arn } }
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
  name        = local.deploy_boundary_name
  description = "The most that a role made by the apply roles can ever do"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ChangePages"
        Effect   = "Allow"
        Action   = ["s3:ListBucket", "s3:PutObject", "s3:DeleteObject"]
        Resource = flatten([for arn in values(local.site_bucket_arns) : [arn, "${arn}/*"]])
      },
      {
        Sid      = "ClearCache"
        Effect   = "Allow"
        Action   = ["cloudfront:CreateInvalidation"]
        Resource = [local.distribution_arns]
      },
    ]
  })
}
