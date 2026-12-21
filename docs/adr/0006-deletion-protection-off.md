# ADR 0006: `deletion_protection = false` and `ignore_changes = [node_config]` on the cluster

> Français : [0006-deletion-protection-off.fr.md](0006-deletion-protection-off.fr.md)

- **Status**: Accepted
- **Date**: 2026-12-21

## Context

The team destroys and recreates the environments every day to save credits (`infra-down` / `infra-up`, `Terraform Destroy`). The Google provider sets `deletion_protection = true` on clusters by default. Also, the cluster's `node_config` only describes the temporary default pool, removed right after creation (`remove_default_node_pool = true`).

## Options considered

1. **Keep `deletion_protection = true`** and switch it off before each destroy: an extra apply, easy to forget.
2. **`deletion_protection = false`** and rely on our own safeguards.
3. For `node_config`: leave it as is (plans that want to recreate the cluster) or ignore its drift.

## Decision

`deletion_protection = false` and `lifecycle { ignore_changes = [node_config] }` in `gke.tf`.

## Consequences

- **+** `terraform destroy` works in one step.
- **+** No plan recreates the cluster because of the temporary pool.
- **−** Terraform can delete the cluster without an extra lock. Safeguards: `infra-up.ps1` stops on any replace/delete unless `-AllowReplace`; `infra-down.ps1` requires `-Force` and typing `prod` for prod; `Terraform Destroy` requires typing `destroy`; prod is only applied from an admin tag.
- **−** A real change to the cluster's `node_config` is ignored: node settings belong in the `google_container_node_pool` resources.
