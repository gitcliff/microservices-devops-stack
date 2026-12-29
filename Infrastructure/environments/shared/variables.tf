variable "region" {
  description = "AWS region"
  type        = string
}

variable "repositories" {
  description = "List of ECR repository names"
  type        = list(string)
}
