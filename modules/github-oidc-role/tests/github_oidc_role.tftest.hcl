mock_provider "aws" {
  source          = "../../tests/mocks"
  override_during = plan
}

variables {
  name                     = "example-apply"
  oidc_provider_arn        = "arn:aws:iam::111111111111:oidc-provider/token.actions.githubusercontent.com"
  github_repository        = "XYIAN@1/terraform-aws-guardrails@2"
  github_environment       = "prod"
  permissions_boundary_arn = "arn:aws:iam::111111111111:policy/boundary"
  policy_statements = [{
    sid       = "ReadOneFile"
    actions   = ["s3:GetObject"]
    resources = ["arn:aws:s3:::example/file"]
  }]
}

run "trusts_one_environment_of_one_repository" {
  command = plan

  assert {
    condition = jsondecode(aws_iam_role.this.assume_role_policy).Statement == [{
      Effect    = "Allow"
      Principal = { Federated = "arn:aws:iam::111111111111:oidc-provider/token.actions.githubusercontent.com" }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          "token.actions.githubusercontent.com:sub" = "repo:XYIAN@1/terraform-aws-guardrails@2:environment:prod"
        }
      }
    }]
    error_message = "The role must trust exactly one GitHub environment."
  }
}

run "is_short_lived_and_bounded" {
  command = plan

  assert {
    condition     = aws_iam_role.this.max_session_duration == 3600
    error_message = "Sessions must end after an hour."
  }

  assert {
    condition     = aws_iam_role.this.permissions_boundary == "arn:aws:iam::111111111111:policy/boundary"
    error_message = "The role must keep the boundary it was given."
  }
}

run "grants_the_given_statements_and_nothing_else" {
  command = plan

  assert {
    condition = jsondecode(aws_iam_role_policy.this.policy).Statement == [{
      Sid      = "ReadOneFile"
      Effect   = "Allow"
      Action   = ["s3:GetObject"]
      Resource = ["arn:aws:s3:::example/file"]
    }]
    error_message = "The policy must hold only what was asked for."
  }
}

run "refuses_wildcards_in_the_trust" {
  command = plan

  variables {
    github_repository  = "XYIAN/*"
    github_environment = "*"
  }

  expect_failures = [var.github_repository, var.github_environment]
}

run "refuses_a_statement_that_allows_every_action" {
  command = plan

  variables {
    policy_statements = [{
      sid       = "Everything"
      actions   = ["*"]
      resources = ["*"]
    }]
  }

  expect_failures = [var.policy_statements]
}
