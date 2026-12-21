provider "google" {
  project = var.project_id
  region  = var.region
}

# Short-lived OAuth token of the current identity (you locally, the deployer SA in CI)
data "google_client_config" "default" {}

# Helm talks to our GKE cluster: endpoint and CA come from the cluster resource,
# auth is a short-lived Google token (no kubeconfig file needed)
provider "helm" {
  kubernetes = {
    host                   = "https://${google_container_cluster.main.endpoint}"
    token                  = data.google_client_config.default.access_token
    cluster_ca_certificate = base64decode(google_container_cluster.main.master_auth[0].cluster_ca_certificate)
  }
}