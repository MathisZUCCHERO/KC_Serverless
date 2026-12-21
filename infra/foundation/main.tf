resource "google_project_service" "compute" {
  service            = "compute.googleapis.com"
  disable_on_destroy = false
}

resource "google_compute_network" "main" {
  name                    = "kc-${var.environment}-vpc"
  auto_create_subnetworks = false
  routing_mode            = "REGIONAL"

  depends_on = [google_project_service.compute]
}

resource "google_compute_subnetwork" "main" {
  name          = "kc-${var.environment}-vpc-subnet"
  region        = var.region
  network       = google_compute_network.main.id
  ip_cidr_range = var.subnet_cidr

  private_ip_google_access = true

  secondary_ip_range {
    range_name    = "pods"
    ip_cidr_range = var.pods_cidr
  }

  secondary_ip_range {
    range_name    = "services"
    ip_cidr_range = var.services_cidr
  }
}

# Cloud Router: regional control-plane component that hosts the NAT config
resource "google_compute_router" "main" {
  name    = "kc-${var.environment}-router"
  region  = var.region
  network = google_compute_network.main.id
}

# Cloud NAT: lets private nodes reach the internet (GitHub, image registries)
# without being reachable from it
resource "google_compute_router_nat" "main" {
  name                               = "kc-${var.environment}-nat"
  router                             = google_compute_router.main.name
  region                             = var.region
  nat_ip_allocate_option             = "AUTO_ONLY"                      # Google allocates the public egress IPs
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES" # nodes and pods can both egress

  log_config {
    enable = true
    filter = "ERRORS_ONLY" # log only failed translations (keeps logging cheap)
  }
}
