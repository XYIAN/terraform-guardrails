output "state_bucket_name" {
  description = "Bucket for the state, for the backend file of each environment."
  value       = module.state_bucket.name
}

output "plan_role_arns" {
  description = "Roles that can only read, by environment. Set them as AWS_ROLE_ARN in the GitHub environments dev-plan and prod-plan."
  value       = { for environment, role in module.plan_role : environment => role.arn }
}

output "apply_role_arns" {
  description = "Roles that can change an environment. Set them as AWS_ROLE_ARN in the GitHub environments dev and prod."
  value       = { for environment, role in module.apply_role : environment => role.arn }
}
