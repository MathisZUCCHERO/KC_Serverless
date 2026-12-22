# Kubernetes Engine API
resource "google_project_service" "container" {
  service            = "container.googleapis.com"
  disable_on_destroy = false
}

# Dedicated, least-privilege identity for the nodes
# (instead of the default compute SA, which is project Editor)
resource "google_service_account" "gke_nodes" {
  count = var.enable_cluster ? 1 : 0

  account_id   = "kc-${var.environment}-gke-nodes"
  display_name = "GKE nodes (${var.environment})"
}

# Minimal role for nodes: write logs/metrics, pull images
resource "google_project_iam_member" "gke_nodes_default" {
  count = var.enable_cluster ? 1 : 0

  project = var.project_id
  role    = "roles/container.defaultNodeServiceAccount"
  member  = "serviceAccount:${google_service_account.gke_nodes[0].email}"
}

resource "google_container_cluster" "main" {
  count = var.enable_cluster ? 1 : 0

  name     = "kc-${var.environment}-gke"
  location = var.zone # zonal cluster: a single zone, cheaper

  # GKE requires a default pool at creation; we delete it right away
  # and manage our own pools as separate resources (step 3)
  remove_default_node_pool = true
  initial_node_count       = 1
  node_config {
    service_account = google_service_account.gke_nodes[0].email # even the temporary pool avoids the default SA
  }

  network    = google_compute_network.main.id
  subnetwork = google_compute_subnetwork.main.id

  # VPC-native: pod and service IPs come from the subnet secondary ranges
  networking_mode = "VPC_NATIVE"
  ip_allocation_policy {
    cluster_secondary_range_name  = "pods"
    services_secondary_range_name = "services"
  }

  # Private nodes: no public IP on nodes, egress goes through Cloud NAT.
  # The control plane endpoint stays reachable (protected by IAM + RBAC).
  private_cluster_config {
    enable_private_nodes    = true
    enable_private_endpoint = false
  }

  # Lets pods impersonate a GCP service account without keys
  workload_identity_config {
    workload_pool = "${var.project_id}.svc.id.goog"
  }

  # Automatic, tested GKE upgrades
  release_channel {
    channel = "REGULAR"
  }

  # Scale down idle nodes faster (better for CI bursts and for the demo)
  cluster_autoscaling {
    autoscaling_profile = "OPTIMIZE_UTILIZATION"
  }

  # Metrics go to Google Managed Prometheus (nothing stored in the cluster)
  monitoring_config {
    managed_prometheus {
      enabled = true
    }
  }

  # Filestore (managed NFS) is never used here: disabling its CSI driver
  # frees memory on the small system node
  addons_config {
    gcp_filestore_csi_driver_config {
      enabled = false
    }
  }

  # Provider default is true: it would block `terraform destroy`
  deletion_protection = false

  # node_config only configures the temporary default pool, which is deleted
  # right after creation. Ignore its drift, otherwise every plan would try to
  # recreate the whole cluster.
  lifecycle {
    ignore_changes = [node_config]
  }

  depends_on = [
    google_project_service.container,
    google_project_iam_member.gke_nodes_default,
  ]
}

# --- System pool: small, always on ------------------------------------------
# Hosts GKE system pods and the ARC controller/listener, which watch GitHub
# for pending jobs and create runner pods in the runners pool.
resource "google_container_node_pool" "system" {
  count = var.enable_cluster ? 1 : 0

  name     = "system"
  cluster  = google_container_cluster.main[0].id
  location = var.zone

  node_count = 1 # fixed size, no autoscaling

  management {
    auto_repair  = true # recreate unhealthy nodes
    auto_upgrade = true # follow the cluster's release channel
  }

  node_config {
    machine_type    = "e2-medium" # 2 vCPU (shared), 2 GB; bump to e2-medium if pods stay Pending
    disk_type       = "pd-standard"
    disk_size_gb    = 30
    service_account = google_service_account.gke_nodes[0].email
    oauth_scopes    = ["https://www.googleapis.com/auth/cloud-platform"] # access is restricted by IAM, not scopes

    labels = {
      pool = "system"
    }

    # Required for Workload Identity on this pool
    workload_metadata_config {
      mode = "GKE_METADATA"
    }
  }
}

# --- Runners pool: scales 0 -> N with CI demand -----------------------------
resource "google_container_node_pool" "runners" {
  count = var.enable_cluster ? 1 : 0

  name     = "runners"
  cluster  = google_container_cluster.main[0].id
  location = var.zone

  # Cluster Autoscaler: adds nodes when runner pods are Pending,
  # removes them when idle. 0 = no cost when there is no CI.
  autoscaling {
    min_node_count = 0
    max_node_count = 3 # hard cap: protects the free credits
  }

  management {
    auto_repair  = true
    auto_upgrade = true
  }

  node_config {
    machine_type    = "e2-standard-2" # 2 vCPU, 8 GB: enough for terraform/builds
    spot            = true            # much cheaper; a preempted job can be re-run
    disk_type       = "pd-standard"
    disk_size_gb    = 50 # runner images are large
    service_account = google_service_account.gke_nodes[0].email
    oauth_scopes    = ["https://www.googleapis.com/auth/cloud-platform"]

    labels = {
      pool = "runners"
    }

    # Only pods that tolerate this taint (our runner pods) can run here
    taint {
      key    = "workload"
      value  = "runners"
      effect = "NO_SCHEDULE"
    }

    workload_metadata_config {
      mode = "GKE_METADATA"
    }
  }
}