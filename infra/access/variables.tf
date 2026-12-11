variable "project_id" {
  type        = string
  description = "ID du projet GCP"
}

variable "environment" {
  type        = string
  description = "Nom de l'environnement GitHub (dev ou prd)"
}

variable "state_bucket" {
  type        = string
  description = "Bucket du state Terraform de cet environnement"
}

variable "github_repo" {
  type        = string
  description = "Seul repo autorisé à s'authentifier"
  default     = "MathisZUCCHERO/KC_Serverless"
}

variable "deployer_roles" {
  type        = list(string)
  description = "Rôles projet du service account de déploiement"
  default = [
    "roles/compute.networkAdmin",
    "roles/serviceusage.serviceUsageAdmin",
  ]
}
