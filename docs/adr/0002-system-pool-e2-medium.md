# ADR 0002: `e2-medium` for the system pool

> Français : [0002-system-pool-e2-medium.fr.md](0002-system-pool-e2-medium.fr.md)

- **Status**: Accepted
- **Date**: 2026-12-21

## Context

The `system` pool is one fixed node that is always on. It hosts the GKE system pods, ESO (controller, webhook, cert controller) and the ARC controller and listener. Its size drives the fixed cost of each environment.

## Options considered

1. **Smaller machine type**: cheaper. Measured: even with the Filestore CSI driver disabled (`gcp_filestore_csi_driver_config.enabled = false`), the node used **72 %** of its memory, leaving little room before evictions or OOM-killed pods.
2. **`e2-medium`**: same workloads use **42 %** of the memory.
3. **Two small nodes**: more fixed cost and more system pods.

## Decision

`machine_type = "e2-medium"` for the `system` pool, still a single node (`node_count = 1`). Explicit small requests on the ESO and ARC pods.

## Consequences

- **+** Memory headroom: system pods are not evicted or killed, and there is room for the next components.
- **−** Slightly higher fixed cost, accepted.
- **−** The comment next to `machine_type` in `gke.tf` ("bump to e2-medium if pods stay Pending") is outdated: the pool is already `e2-medium`.
