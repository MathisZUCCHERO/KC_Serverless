# infra/foundation

> Français : [README.fr.md](README.fr.md)

Terraform stack for the shared base of each environment: network (both envs), GKE cluster, External Secrets Operator and Actions Runner Controller (prod only, `enable_cluster`). One state per environment. Details: [docs/architecture.md](../../docs/architecture.md).

## Files

| File | Content |
|---|---|
| `version.tf` | Terraform `>= 1.9`, providers `google ~> 7.0`, `helm ~> 3.0` |
| `backend.tf` | empty `gcs` backend, filled by `backends/<env>.hcl` |
| `backends/dev.hcl`, `backends/prod.hcl` | state bucket of the env, prefix `foundation` |
| `providers.tf` | Google provider (project, region); Helm provider connected to the cluster of this stack with a short-lived Google token (`try()`: empty values when there is no cluster) |
| `variables.tf` | inputs (no secret among them) |
| `dev.tfvars`, `prod.tfvars` | values per env: project, CIDRs, zone, chart versions, GitHub App IDs |
| `main.tf` | Compute API, VPC, subnet + `pods` / `services` ranges, Cloud Router, Cloud NAT |
| `gke.tf` | GKE API, node SA, zonal cluster, `system` and `runners` node pools (all but the API: `count` on `enable_cluster`) |
| `eso.tf` | Secret Manager API, ESO SA + Workload Identity, ESO Helm release, `arc-github-secret` release (all but the API: `count` on `enable_cluster`) |
| `arc.tf` | ARC controller and `kc-runners` scale set Helm releases (`count` on `enable_cluster`) |
| `output.tf` | `cluster_name` (used by the scripts), `null` when `enable_cluster = false` |
| `moved.tf` | `moved` blocks from `X` to `X[0]` for the 12 resources that got a `count`: an older state keeps its objects instead of destroying and recreating them. Can be removed once every state has been applied with it |
| `outputs.tf` | `vpc_id`, `subnet_id` |
| `charts/arc-github-secret/` | local Helm chart: `ClusterSecretStore` + `ExternalSecret` for the ARC credentials |
| `.terraform.lock.hcl` | pinned provider versions (committed on purpose) |

## Variables

| Variable | Default | dev | prod |
|---|---|---|---|
| `project_id` | — | `kc-serverless-cloudnative-dev` | `kc-serverless-cloudnative-prod` |
| `environment` | — (`dev` or `prod` only) | `dev` | `prod` |
| `region` | `europe-west1` | default | default |
| `zone` | — | `europe-west1-b` | `europe-west1-b` |
| `subnet_cidr` | — | `10.10.0.0/20` | `10.20.0.0/20` |
| `pods_cidr` | — | `10.11.0.0/16` | `10.21.0.0/16` |
| `services_cidr` | — | `10.12.0.0/20` | `10.22.0.0/20` |
| `eso_chart_version` | — | `3.0.0` | `3.0.0` |
| `arc_chart_version` | — | `0.15.1` | `0.15.1` |
| `github_repo_url` | — | repo URL | repo URL |
| `arc_github_app_id`, `arc_github_app_installation_id` | — | set (public IDs) | same values |
| `arc_private_key_secret_id` | `arc-github-app-private-key` | default | default |
| `enable_cluster` | — (must be set) | `false` | `true` |

## Usage

Prefer the scripts ([scripts/README.md](../../scripts/README.md)): they add the safety checks. By hand:

```powershell
cd infra/foundation
terraform init -reconfigure -backend-config=backends/dev.hcl
terraform validate
terraform plan -var-file=dev.tfvars
```

With `enable_cluster = false`, the plan only holds the APIs and the network. To preview the cluster resources against the dev state: `terraform plan -var-file=dev.tfvars -var="enable_cluster=true"`.

Before the first apply with `enable_cluster = true` in a project, the secret `arc-github-app-private-key` must exist with one version (see [security.md](../../docs/security.md#create-or-rotate-the-key)).

## Related stack: `infra/access`

`infra/access` (WIF pool and provider, `gha-deployer` SA and its base roles) has the same layout (`backends/`, `<env>.tfvars`), state prefix `access`. It is applied by hand by a project owner.
