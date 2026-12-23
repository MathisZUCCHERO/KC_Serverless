# F3: these resources gained `count`, so their address changed (X -> X[0]).
# `moved` tells Terraform it is the same object: no destroy/recreate.
# Can be removed once every state (dev and prod) has been applied with it.
moved {
  from = google_service_account.gke_nodes
  to   = google_service_account.gke_nodes[0]
}
moved {
  from = google_project_iam_member.gke_nodes_default
  to   = google_project_iam_member.gke_nodes_default[0]
}
moved {
  from = google_container_cluster.main
  to   = google_container_cluster.main[0]
}
moved {
  from = google_container_node_pool.system
  to   = google_container_node_pool.system[0]
}
moved {
  from = google_container_node_pool.runners
  to   = google_container_node_pool.runners[0]
}
moved {
  from = google_service_account.eso
  to   = google_service_account.eso[0]
}
moved {
  from = google_secret_manager_secret_iam_member.eso_arc_key
  to   = google_secret_manager_secret_iam_member.eso_arc_key[0]
}
moved {
  from = google_service_account_iam_member.eso_workload_identity
  to   = google_service_account_iam_member.eso_workload_identity[0]
}
moved {
  from = helm_release.eso
  to   = helm_release.eso[0]
}
moved {
  from = helm_release.arc_github_secret
  to   = helm_release.arc_github_secret[0]
}
moved {
  from = helm_release.arc_controller
  to   = helm_release.arc_controller[0]
}
moved {
  from = helm_release.arc_runner_set
  to   = helm_release.arc_runner_set[0]
}
