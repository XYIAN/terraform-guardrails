output "state_bucket_name" {
  description = "Bucket for the state, for the backend file of each environment."
  value       = module.state_bucket.name
}

output "state_kms_key_arn" {
  description = "Key for the state, for the backend file of each environment."
  value       = aws_kms_key.state.arn
}

output "plan_role_arns" {
  description = "Roles that can only read, by environment. Set them as AWS_ROLE_ARN in the GitHub environments aws-dev-plan and aws-prod-plan."
  value       = { for environment, role in module.plan_role : environment => role.arn }
}

output "apply_role_arns" {
  description = "Roles that can change an environment. Set them as AWS_ROLE_ARN in the GitHub environments aws-dev and aws-prod."
  value       = { for environment, role in module.apply_role : environment => role.arn }
}
