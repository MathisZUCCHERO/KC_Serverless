# ADR 0009: GKE, ESO and ARC in prod only

> Français : [0009-cluster-in-prod-only.fr.md](0009-cluster-in-prod-only.fr.md)

- **Status**: Accepted
- **Date**: 2026-12-22

## Context

The cluster exists to host the self-hosted runners (ARC), which serve the whole repository: `github_repo_url` and the GitHub App IDs are the same in `dev.tfvars` and `prod.tfvars`. With a cluster in each environment, both would register a scale set named `kc-runners` on the same repository. Each cluster also keeps a fixed `system` node, and the GKE free tier covers one zonal cluster per billing account (see [costs](../runbooks/costs.md)).

## Options considered

1. **A cluster in each environment** (code before F3): two runner fleets for one repository, twice the fixed cost.
2. **A cluster in prod only**, behind a boolean in the same stack.

## Decision

Variable `enable_cluster` (bool, no default: each `<env>.tfvars` states it), `false` in dev and `true` in prod. The 12 resources of `gke.tf`, `eso.tf` and `arc.tf` that make up the cluster and what runs in it have `count = var.enable_cluster ? 1 : 0`. The APIs and the network stay in both environments. The Helm provider uses `try()` and the output `cluster_name` uses `one()`, so both work without a cluster. `moved.tf` maps `X` to `X[0]` so an existing state is not recreated.

## Consequences

- **+** One cluster and one runner fleet; dev only pays for the network.
- **+** Dev still applies the network and API changes first, and `Plan (dev)` still runs on every PR.
- **−** Cluster, ESO and ARC changes are applied in prod without a dev run first. `Plan (dev)` no longer shows them: read `Plan (prod)`, or run `terraform plan -var-file=dev.tfvars -var="enable_cluster=true"`.
- **−** Testing the runners needs prod up.
- Supersedes the "each environment needs a GKE cluster" part of [ADR 0001](0001-zonal-gke-cluster.md); the zonal choice still holds.
