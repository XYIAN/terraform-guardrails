mock_provider "aws" {
  source          = "../tests/mocks"
  override_during = plan
}

variables {
  github_repository = "XYIAN@1/terraform-aws-guardrails@2"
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
    condition = alltrue([
      for action in flatten(values(local.plan_statements)[*][*].actions) :
      can(regex("^[a-z0-9]+:(Get|List|Describe)", action)) || action == "kms:Decrypt"
    ])
    error_message = "A role that plans may only read."
  }
}

run "keeps_each_role_inside_its_own_state" {
  command = plan

  assert {
    condition = alltrue(flatten([
      for environment in local.environments : [
        for statement in concat(local.apply_statements[environment], local.plan_statements[environment]) : [
          for resource in statement.resources : startswith(resource, "arn:aws:s3:::mock-bucket/${environment}/")
        ] if startswith(statement.sid, "State")
      ]
    ]))
    error_message = "A role may only touch the state of its own environment."
  }
}

run "stops_the_apply_role_from_giving_itself_more_rights" {
  command = plan

  assert {
    condition = alltrue(flatten([
      for statements in values(local.apply_statements) : [
        for statement in statements :
        statement.conditions == { StringEquals = { "iam:PermissionsBoundary" = local.deploy_boundary_arn } }
        if length(setintersection(statement.actions, ["iam:CreateRole", "iam:PutRolePolicy"])) > 0
      ]
    ]))
    error_message = "New roles must carry the boundary."
  }

  assert {
    condition = length(setintersection(
      flatten(values(local.apply_statements)[*][*].actions),
      ["iam:DeleteRolePermissionsBoundary", "iam:PutRolePermissionsBoundary", "iam:CreatePolicyVersion", "iam:AttachRolePolicy", "iam:PassRole"],
    )) == 0
    error_message = "The apply role must not be able to remove or change the boundary."
  }
}
