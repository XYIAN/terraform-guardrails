mock_provider "aws" {
  source          = "../../tests/mocks"
  override_during = plan
}

variables {
  site_repository = "XYIAN@1/example-site@2"
}

run "names_everything_after_the_environment" {
  command = plan

  assert {
    condition     = output.deploy_role_name == "guardrails-prod-deploy"
    error_message = "The role must carry the name of its environment."
  }

  assert {
    condition     = local.bucket_name == "guardrails-prod-site-111111111111"
    error_message = "The bucket name must be unique to the account and environment."
  }
}

run "lets_the_site_repository_publish_pages_and_nothing_else" {
  command = plan

  assert {
    condition     = toset(flatten(local.deploy_statements[*].actions)) == toset(["s3:ListBucket", "s3:PutObject", "s3:DeleteObject", "cloudfront:CreateInvalidation"])
    error_message = "Publishing needs these four actions only."
  }

  assert {
    condition     = !contains(flatten(local.deploy_statements[*].resources), "*")
    error_message = "Every statement must name its resource."
  }
}

run "limits_who_and_what_the_deploy_role_is" {
  command = plan

  assert {
    condition     = module.deploy_role.subject == "repo:XYIAN@1/example-site@2:environment:prod"
    error_message = "Only the prod environment of the site repository may publish."
  }

  assert {
    condition     = module.deploy_role.permissions_boundary_arn == "arn:aws:iam::111111111111:policy/guardrails-prod-deploy-boundary"
    error_message = "The role must carry the boundary of its environment."
  }
}
