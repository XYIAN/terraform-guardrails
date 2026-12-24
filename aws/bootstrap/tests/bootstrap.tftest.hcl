mock_provider "aws" {
  source          = "../tests/mocks"
  override_during = plan
}

variables {
  github_repository = "XYIAN@1/terraform-guardrails@2"
}

run "creates_a_plan_and_an_apply_role_for_each_environment" {
  command = plan

  assert {
    condition     = toset(keys(output.plan_role_arns)) == toset(["dev", "prod"])
    error_message = "Each environment needs a role that plans."
  }

  assert {
    condition     = toset(keys(output.apply_role_arns)) == toset(["dev", "prod"])
    error_message = "Each environment needs a role that applies."
  }
}

run "encrypts_the_state_with_a_rotating_key" {
  command = plan

  assert {
    condition     = aws_kms_key.state.enable_key_rotation
    error_message = "The key must rotate."
  }

  assert {
    condition     = output.state_kms_key_arn == aws_kms_key.state.arn
    error_message = "The backend needs the key. Without it, Terraform encrypts the state with a key of S3."
  }
}

run "gives_the_plan_role_no_way_to_change_anything" {
  command = plan

  assert {
    condition = alltrue(flatten([
      for role in values(module.plan_role) : [
        for action in flatten(jsondecode(role.policy).Statement[*].Action) :
        can(regex("^[a-z0-9]+:(Get|List)", action)) || action == "kms:Decrypt"
      ]
    ]))
    error_message = "A role that plans may only read."
  }
}

run "trusts_each_role_to_one_github_environment" {
  command = plan

  assert {
    condition = { for name, role in module.plan_role : name => role.subject } == {
      dev  = "repo:XYIAN@1/terraform-guardrails@2:environment:aws-dev-plan"
      prod = "repo:XYIAN@1/terraform-guardrails@2:environment:aws-prod-plan"
    }
    error_message = "Only the plan environments may use the plan roles."
  }

  assert {
    condition = { for name, role in module.apply_role : name => role.subject } == {
      dev  = "repo:XYIAN@1/terraform-guardrails@2:environment:aws-dev"
      prod = "repo:XYIAN@1/terraform-guardrails@2:environment:aws-prod"
    }
    error_message = "Only the environments that a person must approve may use the apply roles."
  }
}

run "keeps_each_role_inside_its_own_environment" {
  command = plan

  assert {
    condition = alltrue([
      for role in [module.plan_role["dev"], module.apply_role["dev"]] : !strcontains(role.policy, "prod")
    ])
    error_message = "A role for dev may not name anything in prod."
  }

  assert {
    condition = alltrue([
      for role in [module.plan_role["prod"], module.apply_role["prod"]] : !strcontains(role.policy, "dev")
    ])
    error_message = "A role for prod may not name anything in dev."
  }

  assert {
    condition = alltrue(flatten([
      for environment, role in module.apply_role : [
        for statement in jsondecode(role.policy).Statement :
        try(statement.Condition.StringEqualsIfExists["aws:ResourceTag/Environment"], "") == environment
        if length(setintersection(flatten([statement.Action]), ["cloudfront:TagResource"])) > 0
      ]
    ]))
    error_message = "A role may not take over a distribution of another environment."
  }

  assert {
    condition = alltrue(flatten([
      for environment, role in module.apply_role : [
        for statement in jsondecode(role.policy).Statement :
        try(statement.Condition.StringEquals["aws:ResourceTag/Environment"], "") == environment
        if contains(flatten([statement.Action]), "cloudfront:UpdateDistribution")
      ]
    ]))
    error_message = "A role may only change distributions that carry the tag of its environment."
  }
}

run "limits_what_new_roles_can_do" {
  command = plan

  assert {
    condition = alltrue(flatten([
      for environment, role in module.apply_role : [
        for statement in jsondecode(role.policy).Statement :
        statement.Condition == { StringEquals = { "iam:PermissionsBoundary" = local.deploy_boundary_arns[environment] } }
        if length(setintersection(flatten([statement.Action]), ["iam:CreateRole", "iam:PutRolePolicy"])) > 0
      ]
    ]))
    error_message = "New roles must carry the boundary of their environment."
  }

  assert {
    condition = alltrue([
      for role in values(module.apply_role) : length(setintersection(
        flatten(jsondecode(role.policy).Statement[*].Action),
        ["iam:DeleteRolePermissionsBoundary", "iam:PutRolePermissionsBoundary", "iam:CreatePolicyVersion", "iam:AttachRolePolicy", "iam:PassRole"],
      )) == 0
    ])
    error_message = "The apply role must not be able to remove or change the boundary."
  }

  assert {
    condition = (
      !strcontains(aws_iam_policy.deploy_boundary["dev"].policy, "prod") &&
      !strcontains(aws_iam_policy.deploy_boundary["prod"].policy, "dev")
    )
    error_message = "A role made in one environment may not reach the other."
  }

  assert {
    condition = toset(flatten(jsondecode(aws_iam_policy.deploy_boundary["prod"].policy).Statement[*].Action)) == toset([
      "s3:ListBucket", "s3:PutObject", "s3:DeleteObject", "cloudfront:CreateInvalidation",
    ])
    error_message = "The boundary allows publishing pages and nothing else."
  }
}
