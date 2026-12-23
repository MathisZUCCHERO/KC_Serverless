# --- ARC controller: one per cluster, lands on the system pool (no toleration)
resource "helm_release" "arc_controller" {
  count = var.enable_cluster ? 1 : 0

  name             = "arc"
  namespace        = "arc-systems"
  create_namespace = true
  repository       = "oci://ghcr.io/actions/actions-runner-controller-charts"
  chart            = "gha-runner-scale-set-controller"
  version          = var.arc_chart_version

  values = [yamlencode({
    resources = { requests = { cpu = "10m", memory = "64Mi" } }
  })]

  depends_on = [google_container_node_pool.system]
}

# --- Runner scale set: the release name is the `runs-on` label -------------
resource "helm_release" "arc_runner_set" {
  count = var.enable_cluster ? 1 : 0

  name             = "kc-runners" # workflows use: runs-on: kc-runners
  namespace        = "arc-runners"
  create_namespace = true
  repository       = "oci://ghcr.io/actions/actions-runner-controller-charts"
  chart            = "gha-runner-scale-set"
  version          = var.arc_chart_version

  values = [yamlencode({
    githubConfigUrl    = var.github_repo_url
    githubConfigSecret = "arc-github-app" # synced by ESO from Secret Manager (step 6)

    minRunners = 0 # no idle runner, so no node kept alive without CI
    maxRunners = 6 # 3 nodes max x 2 runners per node

    # Which controller manages this set (default name = "<release>-gha-rs-controller")
    controllerServiceAccount = {
      namespace = "arc-systems"
      name      = "arc-gha-rs-controller"
    }

    # Runner pods are forced onto the runners pool
    template = {
      spec = {
        nodeSelector = { pool = "runners" } # label set on the pool (step 3)
        tolerations = [{                    # "key" for the pool taint (step 3)
          key      = "workload"
          operator = "Equal"
          value    = "runners"
          effect   = "NoSchedule"
        }]
        containers = [{
          name    = "runner"
          image   = "ghcr.io/actions/actions-runner:latest"
          command = ["/home/runner/run.sh"]
          # Requests drive scaling: 2 runners fit on an e2-standard-2,
          # a 3rd one stays Pending, which makes the autoscaler add a node
          resources = { requests = { cpu = "800m", memory = "2Gi" } }
        }]
      }
    }
  })]

  depends_on = [
    helm_release.arc_controller,    # ARC CRDs and controller first
    helm_release.arc_github_secret, # GitHub credentials synced by ESO
    google_container_node_pool.runners,
    google_compute_router_nat.main,
  ]
}