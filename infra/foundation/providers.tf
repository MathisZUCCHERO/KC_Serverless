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
    # try(): no cluster in dev, so fall back to empty values (Helm is never used there)
    host                   = try("https://${google_container_cluster.main[0].endpoint}", "")
    token                  = data.google_client_config.default.access_token
    cluster_ca_certificate = try(base64decode(google_container_cluster.main[0].master_auth[0].cluster_ca_certificate), "")
  }
}