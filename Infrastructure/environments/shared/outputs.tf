output "ecr_urls" {
  description = "ECR repository URLs"
  value       = module.ecr.repository_urls
}

output "github_actions_role_arn" {
  description = "IAM role ARN for GitHub Actions ECR push via OIDC"
  value       = module.ecr.github_actions_role_arn
}
