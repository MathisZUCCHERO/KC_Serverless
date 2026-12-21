# .github/workflows

> Français : [README.fr.md](README.fr.md)

GitHub Actions workflows. The Terraform ones work on `infra/foundation`, run on `ubuntu-latest` and authenticate to GCP with WIF, using the GitHub environment variables `WIF_PROVIDER` and `DEPLOYER_SA`. Terraform version: `1.17.3` (`TF_VERSION`).

| Workflow | File | Trigger | What it does |
|---|---|---|---|
| Terraform CI | `terraform-ci.yml` | pull request to `main` | job `Format check`: `terraform fmt -check -recursive infra`; then jobs `Plan (dev)` and `Plan (prod)` in parallel: `init`, `validate`, `plan -lock-timeout=5m` |
| Terraform Deploy | `terraform-deploy.yml` | push of a tag `v*` | `Apply dev`, then `Apply prod` only if dev succeeded (`apply -auto-approve`) |
| Terraform Destroy | `terraform-destroy.yml` | manual (`workflow_dispatch`) | destroys the chosen env (`dev` or `prod`) only if the `confirm` input is exactly `destroy` |
| Enable auto-merge | `auto-merge.yml` | PR opened, reopened or ready for review | turns on squash auto-merge + branch deletion, except on drafts |
| runner-smoke-test | `runner-smoke-test.yml` | manual (`workflow_dispatch`) | runs N parallel jobs (`sleep`) on `kc-runners` or `ubuntu-latest` to test ARC and the node autoscaling |

`Terraform Deploy` and `Terraform Destroy` share the concurrency group `terraform-deploy` (`cancel-in-progress: false`): they never run at the same time, and a running one is never cancelled.

## Usage

```powershell
gh workflow list
gh run list --limit 10
gh run view <run-id> --log-failed

# Destroy an environment (prod: think twice)
gh workflow run terraform-destroy.yml -f env=dev -f confirm=destroy

# Runner test, 3 parallel jobs of 2 minutes
gh workflow run runner-smoke-test.yml -f runner=kc-runners -f jobs=3 -f duration=120
```

## Rules

- Workflows that manage the foundation (`terraform-*`) stay on `ubuntu-latest`: see [docs/runbooks/runners.md](../../docs/runbooks/runners.md).
- A job that needs GCP must declare `environment: dev` or `environment: prod`: the WIF binding only accepts tokens with that claim ([docs/security.md](../../docs/security.md#workload-identity-federation-ci-to-gcp)).
- How to read the CI results on a PR: [CONTRIBUTING.md](../../CONTRIBUTING.md#4-what-the-ci-does-on-a-pr).
