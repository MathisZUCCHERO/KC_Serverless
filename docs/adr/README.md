# Architecture Decision Records

> Français : [README.fr.md](README.fr.md)

Audience: contributors and the evaluator. One record per decision already visible in the code.
Format: context, options, decision, consequences. A new decision gets the next number; a decision that changes gets a new ADR that supersedes the old one.

| ADR | Decision | Date |
|---|---|---|
| [0001](0001-zonal-gke-cluster.md) | Zonal GKE cluster | 2026-12-21 |
| [0002](0002-system-pool-e2-medium.md) | `e2-medium` for the system pool | 2026-12-21 |
| [0003](0003-spot-runners-autoscaled-from-zero.md) | Spot runners pool, autoscaled from 0 | 2026-12-21 |
| [0004](0004-eso-instead-of-secret-in-state.md) | External Secrets Operator instead of a secret in the Terraform state | 2026-12-21 |
| [0005](0005-local-helm-chart-for-eso-objects.md) | Local Helm chart instead of `kubernetes_manifest` for the ESO objects | 2026-12-21 |
| [0006](0006-deletion-protection-off.md) | `deletion_protection = false` and `ignore_changes = [node_config]` on the cluster | 2026-12-21 |
| [0007](0007-keyless-ci-with-wif.md) | Keyless CI with Workload Identity Federation | 2026-12-11 |
| [0008](0008-release-by-tag.md) | Release by tag, prod gated by a tag ruleset | 2026-12-11 |
| [0009](0009-cluster-in-prod-only.md) | GKE, ESO and ARC in prod only (`enable_cluster`) | 2026-12-22 |
