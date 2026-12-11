# 1) Activer l'API Compute Engine (nécessaire pour tout ce qui est réseau/VM)
resource "google_project_service" "compute" {
  service            = "compute.googleapis.com"
  disable_on_destroy = false # un destroy ne coupe pas l'API (on verra pourquoi à l'étape 6)
}

# 2) Le VPC
resource "google_compute_network" "main" {
  name                    = "kc-${var.environment}-vpc"
  auto_create_subnetworks = false # mode "custom" : pas de subnet auto dans chaque région, on les définit nous-mêmes
  routing_mode            = "REGIONAL"

  depends_on = [google_project_service.compute] # attendre que l'API soit active avant de créer le VPC
}

# 3) Le subnet, dans une région du VPC
resource "google_compute_subnetwork" "main" {
  name          = "kc-${var.environment}-vpc-subnet"
  region        = var.region
  network       = google_compute_network.main.id # ← référence au VPC
  ip_cidr_range = var.subnet_cidr

  # Les machines sans IP publique (futurs nœuds GKE privés) peuvent quand même
  # joindre les API Google (Secret Manager, Artifact Registry…)
  private_ip_google_access = true
}
