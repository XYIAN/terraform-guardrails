output "arn" {
  description = "ARN of the role, for the workflow that uses it."
  value       = aws_iam_role.this.arn
}

output "name" {
  description = "Name of the role."
  value       = aws_iam_role.this.name
}
