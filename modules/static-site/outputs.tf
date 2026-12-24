output "url" {
  description = "Address of the site."
  value       = "https://${aws_cloudfront_distribution.this.domain_name}"
}

output "bucket_name" {
  description = "Bucket to upload the pages to."
  value       = module.bucket.name
}

output "bucket_arn" {
  description = "ARN of the bucket that holds the pages."
  value       = module.bucket.arn
}

output "distribution_id" {
  description = "Distribution whose cache must be cleared after an upload."
  value       = aws_cloudfront_distribution.this.id
}

output "distribution_arn" {
  description = "ARN of the distribution."
  value       = aws_cloudfront_distribution.this.arn
}
