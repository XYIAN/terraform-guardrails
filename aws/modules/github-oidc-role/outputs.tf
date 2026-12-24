output "arn" {
  description = "ARN of the role, for the workflow that uses it."
  value       = aws_iam_role.this.arn
}

output "name" {
  description = "Name of the role."
  value       = aws_iam_role.this.name
}

output "subject" {
  description = "Who may use the role, as GitHub writes it in the token."
  value       = local.subject
}

output "policy" {
  description = "What the role may do, as JSON."
  value       = aws_iam_role_policy.this.policy
}

output "permissions_boundary_arn" {
  description = "Policy that limits the role."
  value       = aws_iam_role.this.permissions_boundary
}
