variable "project_id" {
  type        = string
  description = "GCP project ID"
}

variable "environment" {
  type        = string
  description = "Environment name"

  # Refuse toute autre valeur : une faute de frappe est bloquée dès le plan
  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "Must be 'dev' or 'prod'"
  }
}

variable "region" {
  type        = string
  description = "GCP region ressources"
  default     = "europe-west1" # valeur utilisée si le tfvars ne la précise pas
}

variable "subnet_cidr" {
  type        = string
  description = "Subnet cidr"
}