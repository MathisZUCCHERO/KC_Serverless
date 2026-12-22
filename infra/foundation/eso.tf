# Secret Manager API
resource "google_project_service" "secretmanager" {
  service            = "secretmanager.googleapis.com"
  disable_on_destroy = false
}

# GCP identity used by the ESO pods (through Workload Identity)
resource "google_service_account" "eso" {
  count = var.enable_cluster ? 1 : 0

  account_id   = "kc-${var.environment}-eso"
  display_name = "External Secrets Operator (${var.environment})"
}

# Least privilege: ESO can read ONLY the ARC private key, not every secret of the project
resource "google_secret_manager_secret_iam_member" "eso_arc_key" {
  count = var.enable_cluster ? 1 : 0

  project   = var.project_id
  secret_id = var.arc_private_key_secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.eso[0].email}"

  depends_on = [google_project_service.secretmanager]
}

# Workload Identity: the Kubernetes SA "external-secrets" (namespace "external-secrets")
# is allowed to act as the GCP SA above
resource "google_service_account_iam_member" "eso_workload_identity" {
  count = var.enable_cluster ? 1 : 0

  service_account_id = google_service_account.eso[0].name
  role               = "roles/iam.workloadIdentityUser"
  member             = "serviceAccount:${var.project_id}.svc.id.goog[external-secrets/external-secrets]"

  depends_on = [google_container_cluster.main] # the identity pool exists once the cluster does
}

# ESO itself, installed with Helm
resource "helm_release" "eso" {
  count = var.enable_cluster ? 1 : 0

  name             = "external-secrets"
  namespace        = "external-secrets"
  create_namespace = true
  repository       = "https://charts.external-secrets.io"
  chart            = "external-secrets"
  version          = var.eso_chart_version

  values = [yamlencode({
    installCRDs = true # installs the ExternalSecret / ClusterSecretStore types
    serviceAccount = {
      name = "external-secrets"
      annotations = {
        # Link to the GCP SA: this is what makes Workload Identity work
        "iam.gke.io/gcp-service-account" = google_service_account.eso[0].email
      }
    }
    # Small explicit requests: the system node is sized for this
    resources      = { requests = { cpu = "10m", memory = "64Mi" } }
    webhook        = { resources = { requests = { cpu = "10m", memory = "32Mi" } } }
    certController = { resources = { requests = { cpu = "10m", memory = "32Mi" } } }
  })]

  # Needs nodes to run on, and the identity binding before pods start
  depends_on = [
    google_container_node_pool.system,
    google_service_account_iam_member.eso_workload_identity,
  ]
}

# Our ESO objects (store + external secret) in the namespace where runners will live
resource "helm_release" "arc_github_secret" {
  count = var.enable_cluster ? 1 : 0

  name             = "arc-github-secret"
  namespace        = "arc-runners"
  create_namespace = true
  chart            = "${path.module}/charts/arc-github-secret"

  values = [yamlencode({
    projectId        = var.project_id
    appId            = var.arc_github_app_id
    installationId   = var.arc_github_app_installation_id
    privateKeySecret = var.arc_private_key_secret_id
    targetSecretName = "arc-github-app"
  })]

  # ESO's types must exist (installed by its chart), and ESO must be allowed to read the key
  depends_on = [
    helm_release.eso,
    google_secret_manager_secret_iam_member.eso_arc_key,
    google_compute_router_nat.main,
  ]
}