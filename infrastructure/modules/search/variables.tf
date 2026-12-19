variable "aws_region" {
  description = "The AWS region."
  type        = string
}

variable "common_tags" {
  description = "A map of common tags to apply to all resources."
  type        = map(string)
  default     = {}
}

variable "container_cpu" {
  description = "The CPU units for the search container (1024 = 1 vCPU)."
  type        = number
  default     = 512
}

variable "container_memory" {
  description = "The memory for the search container in MiB."
  type        = number
  default     = 1024
}

variable "efs_security_group_id" {
  description = "The ID of the security group for the EFS mount targets. Required when enable_persistent_storage is true."
  type        = string
  default     = null
}

variable "enable_persistent_storage" {
  description = "Whether to keep the Meilisearch index on an EFS file system between task restarts."
  type        = bool
  default     = true
}

variable "enable_service_discovery" {
  description = "Whether to register the search service in a private DNS namespace."
  type        = bool
  default     = true
}

variable "environment" {
  description = "The environment (e.g., staging, production)."
  type        = string
}

variable "image" {
  description = "The Meilisearch container image, pinned by digest."
  type        = string
  default     = "getmeili/meilisearch:v1.60.1@sha256:886ac790377daf1aa13a837c59591bd763c3d4917c22e098fa86d684dfdba9e3"
}

variable "kms_key_arn" {
  description = "The ARN of the KMS key."
  type        = string
}

variable "log_retention_in_days" {
  description = "The CloudWatch log retention in days."
  type        = number
  default     = 30
}

variable "meilisearch_data_path" {
  description = "The path inside the container that holds the Meilisearch data."
  type        = string
  default     = "/meili_data"

  validation {
    condition     = startswith(var.meilisearch_data_path, "/")
    error_message = "meilisearch_data_path must start with '/'."
  }
}

variable "meilisearch_env" {
  description = "The Meilisearch environment, either development or production."
  type        = string
  default     = "production"

  validation {
    condition     = contains(["development", "production"], var.meilisearch_env)
    error_message = "meilisearch_env must be either 'development' or 'production'."
  }
}

variable "meilisearch_port" {
  description = "The port the Meilisearch server listens on."
  type        = number
  default     = 7700

  validation {
    condition     = var.meilisearch_port > 0 && var.meilisearch_port < 65536
    error_message = "meilisearch_port must be between 1 and 65535."
  }
}

variable "private_subnet_ids" {
  description = "Private subnet IDs for the search task and the EFS mount targets."
  type        = list(string)

  validation {
    condition     = length(var.private_subnet_ids) > 0
    error_message = "private_subnet_ids must contain at least one subnet."
  }
}

variable "project_name" {
  description = "The name of the project."
  type        = string
}

variable "search_security_group_id" {
  description = "The ID of the security group for the search task."
  type        = string
}

variable "secret_recovery_window_in_days" {
  description = "The number of days that Secrets Manager waits before it can delete the secret. Set to 0 to delete immediately."
  type        = number
  default     = 7

  validation {
    condition     = var.secret_recovery_window_in_days == 0 || (var.secret_recovery_window_in_days >= 7 && var.secret_recovery_window_in_days <= 30)
    error_message = "secret_recovery_window_in_days must be 0 or between 7 and 30."
  }
}

variable "use_fargate_spot" {
  description = "Whether to use the Fargate Spot capacity provider."
  type        = bool
  default     = false
}

variable "vpc_id" {
  description = "The ID of the VPC for the private DNS namespace. Required when enable_service_discovery is true."
  type        = string
  default     = null
}
