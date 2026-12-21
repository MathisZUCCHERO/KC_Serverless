# ADR 0007: Keyless CI with Workload Identity Federation

> Français : [0007-keyless-ci-with-wif.fr.md](0007-keyless-ci-with-wif.fr.md)

- **Status**: Accepted
- **Date**: 2026-12-11

## Context

GitHub Actions must run Terraform on GCP for dev and prod. A service account JSON key stored in GitHub never expires and can leak.

## Options considered

1. **SA JSON key in a GitHub secret**: simple, but a long-lived credential to protect and rotate.
2. **Workload Identity Federation**: GitHub's OIDC token is exchanged for a short-lived token of the deployer SA.

## Decision

In `infra/access`, per project: pool `github`, OIDC provider `github-oidc` with `attribute_condition` on the repository, SA `gha-deployer`, and `roles/iam.workloadIdentityUser` granted only to `attribute.environment/<env>`. Workflows use `google-github-actions/auth@v2` with the environment variables `WIF_PROVIDER` and `DEPLOYER_SA`.

## Consequences

- **+** No key to store, leak or rotate; no repository secret exists.
- **+** A job can only act on an environment it declares (`environment: <env>`), and only from this repository.
- **−** Every job that needs GCP must declare `environment:`.
- **−** The `access` stack is applied by hand, and part of the deployer's roles is still granted outside Terraform.
