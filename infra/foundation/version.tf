terraform {
  # Version minimale de Terraform pour lancer ce code
  required_version = ">= 1.9"

  required_providers {
    google = {
      source  = "hashicorp/google" # où le télécharger (registry.terraform.io)
      version = "~> 7.0"           # toute version 7.x, jamais la 8 (changements cassants)
    }
  }
}