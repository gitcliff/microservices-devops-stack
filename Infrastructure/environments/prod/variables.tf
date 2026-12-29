variable "region" {
  description = "AWS region"
  type        = string
}

variable "vpc_name" {
  description = "VPC name"
  type        = string
}

variable "vpc_cidr" {
  description = "VPC CIDR block"
  type        = string
}

variable "availability_zones" {
  description = "List of availability zones"
  type        = list(string)
}

variable "public_subnet_cidrs" {
  description = "CIDR blocks for public subnets"
  type        = list(string)
}

variable "private_subnet_cidrs" {
  description = "CIDR blocks for private subnets"
  type        = list(string)
}

variable "cluster_name" {
  description = "Name of the EKS cluster"
  type        = string
}

variable "node_group_name" {
  description = "EKS node group name"
  type        = string
}

variable "instance_types" {
  description = "Instance types for worker nodes"
  type        = list(string)
}

variable "capacity_type" {
  description = "ON_DEMAND or SPOT"
  type        = string
  default     = "ON_DEMAND"
}

variable "desired_size" {
  description = "Desired number of worker nodes"
  type        = number
}

variable "min_size" {
  description = "Minimum number of worker nodes"
  type        = number
}

variable "max_size" {
  description = "Maximum number of worker nodes"
  type        = number
}

variable "disk_size" {
  description = "Disk size in GiB for worker nodes"
  type        = number
  default     = 30
}

variable "access_entries" {
  description = "List of EKS access entries for cluster authentication"
  type = list(object({
    principal_arn     = string
    type              = optional(string, "STANDARD")
    policy_arn        = optional(string)
    access_scope_type = optional(string, "cluster")
    namespaces        = optional(list(string), [])
  }))
  default = []
}

# --- Environment-specific variables ---

variable "policy_mode" {
  description = "Kyverno policy validation failure action: Audit or Enforce"
  type        = string
  default     = "Enforce"
}

variable "retention_days" {
  description = "Number of days to retain backup snapshots"
  type        = number
  default     = 30
}

variable "enable_continuous_backup" {
  description = "Enable continuous (point-in-time) backup for EBS volumes"
  type        = bool
  default     = true
}
