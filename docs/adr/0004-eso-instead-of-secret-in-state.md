# ADR 0004: External Secrets Operator instead of a secret in the Terraform state

> Français : [0004-eso-instead-of-secret-in-state.fr.md](0004-eso-instead-of-secret-in-state.fr.md)

- **Status**: Accepted
- **Date**: 2026-12-21

## Context

ARC needs the GitHub App private key inside the cluster as a Kubernetes Secret. Anything Terraform reads or creates is written in plain text in the state (GCS bucket).

## Options considered

1. **Terraform reads the key** (Secret Manager data source or a variable from a GitHub secret) **and creates the Kubernetes Secret**: simple, but the key ends up in the state, and possibly in CI logs or variables.
2. **Create the Kubernetes Secret by hand with kubectl**: nothing in the state, but lost at every destroy and not reproducible.
3. **External Secrets Operator + Secret Manager + Workload Identity**: the key stays in Secret Manager; a pod with its own GCP identity copies it into the cluster.

## Decision

ESO, installed by Terraform (`helm_release.eso`), with the GCP SA `kc-<env>-eso` bound through Workload Identity and allowed to read **only** `arc-github-app-private-key`. The secret itself is created by hand in Secret Manager; Terraform only knows its name.

## Consequences

- **+** The key is never in Git, in the state, or in GitHub.
- **+** Rotation without a deploy: `refreshInterval: 1h`.
- **+** Same pattern reusable for the application secrets.
- **−** One more component on the system pool (3 small pods).
- **−** One manual step per project: create the secret and its first version before the first apply.
- **−** The deployer needs a role on the secret to grant ESO access (granted by hand, see security.md).
