output "namespace" {
  description = "Namespace where the External Secrets Operator is installed"
  value       = kubernetes_namespace_v1.external_secrets.metadata[0].name
}

output "irsa_role_arn" {
  description = "IAM role ARN used by the External Secrets Operator"
  value       = aws_iam_role.external_secrets_irsa.arn
}

output "secret_arn" {
  description = "ARN of the AWS Secrets Manager secret for boutique app"
  value       = aws_secretsmanager_secret.boutique.arn
}

output "secret_name" {
  description = "Name of the AWS Secrets Manager secret for boutique app"
  value       = aws_secretsmanager_secret.boutique.name
}

output "cluster_secret_store_name" {
  description = "Name of the ClusterSecretStore resource"
  value       = "aws-secrets-manager"
}
