output "site_url" {
  description = "Address of the site."
  value       = module.site.url
}

output "site_bucket_name" {
  description = "Bucket to upload the pages to."
  value       = module.site.bucket_name
}

output "site_distribution_id" {
  description = "Distribution whose cache must be cleared after an upload."
  value       = module.site.distribution_id
}

output "deploy_role_name" {
  description = "Name of the role that publishes pages."
  value       = module.deploy_role.name
}

output "deploy_role_arn" {
  description = "ARN of the role that publishes pages, for the workflow of the site repository."
  value       = module.deploy_role.arn
}
