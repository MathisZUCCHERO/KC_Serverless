# KC_Serverless

> Français : [README.fr.md](README.fr.md)

KC_Serverless is the team project of the Epitech module "Cloud Native: DevOps, IaC & Serverless", built on Google Cloud Platform.
This repository holds the **infrastructure as code** (Terraform + Helm), the **CI/CD** (GitHub Actions, keyless auth to GCP) and the **scripts** to start and stop an environment.
The serverless application itself is not in the repository yet.

## Status (2026-12-22)

| Component | Code | Deployed |
|---|---|---|
| Remote state (one GCS bucket per env) | created outside Terraform | dev, prod |
| VPC, subnet, Cloud Router, Cloud NAT | `infra/foundation/main.tf` (on `main`) | dev |
| Keyless CI (WIF) + PR checks, tag deploy, manual destroy | `infra/access/`, `.github/workflows/` (on `main`) | dev, prod (WIF) |
| GKE cluster, `system` + `runners` pools | `infra/foundation/gke.tf` (on `main`, PR #3), prod only since F3 (`enable_cluster`) | dev before F3, now destroyed |
| External Secrets Operator + Secret Manager | `infra/foundation/eso.tf` (on `main`, PR #3), prod only since F3 | dev before F3, now destroyed |
| Actions Runner Controller (`kc-runners`) | `infra/foundation/arc.tf` (on `main`, PR #3), prod only since F3 | dev before F3, now destroyed |
| Serverless app (functions, Pub/Sub, Firestore, frontend) | not started | — |

Prod currently holds no foundation resource. The cluster, ESO and ARC are created in prod only (`enable_cluster = true` in `prod.tfvars`); dev keeps the network and the APIs. The first prod deployment of the foundation will go through CI (tag `vX.Y.Z`). See [ADR 0009](docs/adr/0009-cluster-in-prod-only.md).

## Architecture (foundation)

```mermaid
flowchart LR
  GH["GitHub Actions"] -- "OIDC token" --> WIF["Workload Identity Federation"]
  WIF -- "impersonate" --> DEP["SA gha-deployer"]
  DEP -- "terraform apply" --> VPC

  subgraph GCP["GCP project per env - europe-west1"]
    subgraph VPC["VPC kc-ENV-vpc"]
      subgraph GKE["GKE kc-prod-gke - prod only - zonal europe-west1-b - private nodes"]
        SYS["system pool - e2-medium x1 - ESO, ARC controller + listener"]
        RUN["runners pool - e2-standard-2 Spot - 0 to 3 nodes - runner pods"]
      end
    end
    NAT["Cloud Router + Cloud NAT"]
    SM["Secret Manager - arc-github-app-private-key"]
    GCS["GCS state bucket"]
  end

  SYS -- "Workload Identity" --> SM
  GKE -- "egress" --> NAT
  NAT --> INTERNET["GitHub, image registries"]
  SYS -- "listener polls jobs" --> INTERNET
  DEP --> GCS
```

Details: [docs/architecture.md](docs/architecture.md).

## Prerequisites

| Tool | Version found in the repo |
|---|---|
| Terraform | `>= 1.9` required (`version.tf`), CI uses `1.17.3` |
| Google provider | `~> 7.0` (lock file: `7.46.2`) |
| Helm provider | `~> 3.0` (lock file: `3.3.0`) |
| Google Cloud SDK (`gcloud`) + `gke-gcloud-auth-plugin` | not pinned |
| `kubectl` | not pinned (needed by `infra-up.ps1`) |
| PowerShell | Windows PowerShell 5.1 or PowerShell 7 (scripts are ASCII-only for 5.1) |
| GPG | needed to sign commits, see [CONTRIBUTING.md](CONTRIBUTING.md) |

You also need IAM access to the projects `kc-serverless-cloudnative-dev` and/or `kc-serverless-cloudnative-prod`.

## Quickstart

```powershell
# 1. Log in to GCP (user account + Application Default Credentials used by Terraform)
gcloud auth login
gcloud auth application-default login
gcloud components install gke-gcloud-auth-plugin   # once

# 2. Start dev (plan, confirmation, apply). Dev has no cluster: network only
.\scripts\infra-up.ps1

# 3. Check the runners (prod only, the cluster lives there)
gcloud container clusters get-credentials kc-prod-gke --zone=europe-west1-b --project=kc-serverless-cloudnative-prod
kubectl get nodes -L pool
kubectl get pods -n arc-systems
kubectl get pods -n arc-runners

# 4. Stop dev at the end of the day (nothing billed but the state bucket)
.\scripts\infra-down.ps1
```

Options and troubleshooting: [docs/runbooks/infra-up-down.md](docs/runbooks/infra-up-down.md).

## Repository map

```text
.
├── .github/workflows/       CI/CD: PR checks, tag deploy, manual destroy, auto-merge, runner smoke test
├── docs/
│   ├── architecture.md      components, network, flows
│   ├── security.md          identities, WIF, Workload Identity, secrets
│   ├── gitflow.md           pointer to CONTRIBUTING.md
│   ├── adr/                 architecture decision records
│   ├── diagrams/            draw.io defense diagram (architecture.drawio)
│   └── runbooks/            symptom -> cause -> command sheets
├── infra/
│   ├── access/              WIF pool/provider + deployer SA (one state per env)
│   └── foundation/          VPC, NAT (both envs), GKE, ESO, ARC (prod only), one state per env
│       └── charts/arc-github-secret/   local Helm chart (ClusterSecretStore + ExternalSecret)
└── scripts/                 infra-up.ps1 / infra-down.ps1 (+ shared helpers)
```

## Documentation

- [CONTRIBUTING.md](CONTRIBUTING.md): GitFlow, signed commits, CI, Definition of Done
- [docs/architecture.md](docs/architecture.md): architecture in detail
- [docs/security.md](docs/security.md): security model
- [docs/adr/](docs/adr/README.md): decision records
- [docs/diagrams/](docs/diagrams/README.md): draw.io defense diagram
- Runbooks: [infra up/down](docs/runbooks/infra-up-down.md), [Terraform troubleshooting](docs/runbooks/terraform-troubleshooting.md), [runners](docs/runbooks/runners.md), [costs](docs/runbooks/costs.md)
- Folder guides: [infra/foundation](infra/foundation/README.md), [scripts](scripts/README.md), [.github/workflows](.github/workflows/README.md)
