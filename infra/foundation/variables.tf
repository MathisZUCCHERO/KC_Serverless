variable "project_id" {
  type        = string
  description = "GCP project ID"
}

variable "environment" {
  type        = string
  description = "Environment name"

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "Must be 'dev' or 'prod'"
  }
}

variable "region" {
  type        = string
  description = "GCP region ressources"
  default     = "europe-west1"
}

variable "subnet_cidr" {
  type        = string
  description = "Subnet cidr"
}