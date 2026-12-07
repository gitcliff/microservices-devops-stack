variable "cluster_name" {
  description = "Name of the EKS cluster (used for IAM naming)"
  type        = string
}

variable "region" {
  description = "AWS region for Secrets Manager"
  type        = string
}

variable "namespace" {
  description = "Kubernetes namespace for the External Secrets Operator"
  type        = string
  default     = "external-secrets"
}

variable "chart_version" {
  description = "Helm chart version for external-secrets"
  type        = string
  default     = "0.12.1"
}

variable "service_account_name" {
  description = "Kubernetes service account name for the operator"
  type        = string
  default     = "external-secrets-sa"
}

variable "oidc_provider_arn" {
  description = "ARN of the EKS OIDC identity provider"
  type        = string
}

variable "oidc_provider_url" {
  description = "URL of the EKS OIDC provider (without https://)"
  type        = string
}

variable "rotation_interval_days" {
  description = "Number of days between automatic secret rotations"
  type        = number
  default     = 30
}

variable "initial_postgres_password" {
  description = "Initial seed value for postgres password in Secrets Manager. Update the real value out-of-band after first apply."
  type        = string
  default     = "CHANGE_ME_VIA_AWS_CLI"
  sensitive   = true
}

variable "initial_jwt_secret" {
  description = "Initial seed value for JWT secret in Secrets Manager. Update the real value out-of-band after first apply."
  type        = string
  default     = "CHANGE_ME_VIA_AWS_CLI"
  sensitive   = true
}

variable "initial_jwt_refresh_secret" {
  description = "Initial seed value for JWT refresh secret in Secrets Manager. Update the real value out-of-band after first apply."
  type        = string
  default     = "CHANGE_ME_VIA_AWS_CLI"
  sensitive   = true
}
