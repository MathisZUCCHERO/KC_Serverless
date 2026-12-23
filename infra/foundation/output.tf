output "cluster_name" {
  description = "Name of the GKE cluster (null when enable_cluster = false)"
  value       = one(google_container_cluster.main[*].name) # one(): the element, or null if the list is empty
}