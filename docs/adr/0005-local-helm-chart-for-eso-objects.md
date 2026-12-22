# ADR 0005: Local Helm chart instead of `kubernetes_manifest` for the ESO objects

> Français : [0005-local-helm-chart-for-eso-objects.fr.md](0005-local-helm-chart-for-eso-objects.fr.md)

- **Status**: Accepted
- **Date**: 2026-12-21

## Context

The `ClusterSecretStore` and the `ExternalSecret` are custom resources whose CRDs are installed by the ESO chart, in the same apply that creates the cluster. The stack must work from an empty environment in a single `apply` (daily `infra-up` / `infra-down`).

## Options considered

1. **`kubernetes_manifest`** (Kubernetes provider): needs a reachable cluster and the CRDs to exist **at plan time**, so the plan fails on an empty environment.
2. **Third-party kubectl provider**: works at apply time, but adds a non-HashiCorp provider.
3. **Small local Helm chart deployed with `helm_release`**: rendered and applied at apply time, after `depends_on`.

## Decision

Chart `infra/foundation/charts/arc-github-secret` (version `0.1.0`) with two templates, deployed by `helm_release.arc_github_secret` after `helm_release.eso` and the IAM binding. Values come from tfvars (`projectId`, `appId`, `installationId`, `privateKeySecret`, `targetSecretName`).

## Consequences

- **+** One `apply` from zero, with only the Helm provider.
- **+** The objects are versioned YAML, readable and lintable (`helm lint`).
- **−** The plan shows changed values, not a detailed diff of the rendered manifests.
- **−** Bump the chart `version` when its templates change.
