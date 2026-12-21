# ADR 0001: Zonal GKE cluster

> Français : [0001-zonal-gke-cluster.fr.md](0001-zonal-gke-cluster.fr.md)

- **Status**: Accepted
- **Date**: 2026-12-21

## Context

Each environment needs a GKE cluster to host the self-hosted runners (ARC). The project runs on free credits, and the team must show node autoscaling with explicit node pools (task F2).

## Options considered

1. **Regional cluster**: control plane replicated in 3 zones. Each node pool is replicated in every zone, so the fixed `system` node would cost 3 times as much.
2. **Autopilot**: no node pools to manage, so we lose the dedicated `runners` pool, its taint, Spot nodes and the 0 to 3 node demo.
3. **Zonal Standard cluster**: one zone, explicit node pools.

## Decision

Zonal Standard cluster in `var.zone` (`europe-west1-b` in dev and prod): `location = var.zone` in `gke.tf`.

## Consequences

- **+** One node per pool instead of one per zone.
- **+** The GKE free tier covers one zonal cluster per billing account.
- **−** The control plane is not highly available: during an upgrade or a zone outage, the Kubernetes API and the runners can be unavailable. Acceptable for CI and a school project.
- **−** Changing the zone recreates the cluster.
