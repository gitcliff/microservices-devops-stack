output "cluster_name" {
  description = "EKS cluster name"
  value       = module.eks.cluster_name
}

output "cluster_endpoint" {
  description = "EKS cluster endpoint"
  value       = module.eks.cluster_endpoint
}

output "vpc_id" {
  description = "VPC ID"
  value       = module.vpc.vpc_id
}

output "argocd_namespace" {
  description = "ArgoCD namespace"
  value       = module.argocd.namespace
}

output "monitoring_namespace" {
  description = "Monitoring namespace"
  value       = module.monitoring.namespace
}

output "kyverno_namespace" {
  description = "Kyverno namespace"
  value       = module.kyverno.namespace
}

output "backup_vault_name" {
  description = "AWS Backup vault name"
  value       = module.backup.vault_name
}

output "backup_plan_id" {
  description = "AWS Backup plan ID"
  value       = module.backup.plan_id
}

output "external_secrets_namespace" {
  description = "External Secrets Operator namespace"
  value       = module.external_secrets.namespace
}

output "external_secrets_secret_arn" {
  description = "ARN of the boutique Secrets Manager secret"
  value       = module.external_secrets.secret_arn
}
