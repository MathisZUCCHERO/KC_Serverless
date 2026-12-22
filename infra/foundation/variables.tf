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

variable "pods_cidr" {
  type        = string
  description = "Secondary range for GKE pod IPs"
}

variable "services_cidr" {
  type        = string
  description = "Secondary range for GKE Service (ClusterIP) IPs"
}

variable "zone" {
  type        = string
  description = "Zone of the (zonal) GKE cluster"
}

variable "eso_chart_version" {
  type        = string
  description = "Pinned version of the external-secrets Helm chart"
}

variable "github_repo_url" {
  type        = string
  description = "Repository the self-hosted runners are registered to"
}

variable "arc_github_app_id" {
  type        = string
  description = "GitHub App ID used by ARC (public identifier, not a secret)"
}

variable "arc_github_app_installation_id" {
  type        = string
  description = "GitHub App installation ID on the repo (public identifier, not a secret)"
}

variable "arc_private_key_secret_id" {
  type        = string
  description = "Secret Manager secret holding the GitHub App private key (created outside Terraform)"
  default     = "arc-github-app-private-key"
}

variable "arc_chart_version" {
  type        = string
  description = "Pinned version of both ARC charts (controller and scale set must match)"
}

variable "enable_cluster" {
  type        = bool
  description = "Create GKE, ESO and ARC (true in prod only: runners live in prod)"
  # No default on purpose: each env must state it explicitly
}