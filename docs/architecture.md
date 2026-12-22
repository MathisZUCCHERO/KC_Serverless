# Architecture

> Français : [architecture.fr.md](architecture.fr.md)

Audience: new team members and the evaluator.

> **Keep the defense diagram [`diagrams/architecture.drawio`](diagrams/architecture.drawio) aligned with this page.** When a component changes here, update the diagram in the same PR. How to edit it: [diagrams/README.md](diagrams/README.md).

This page describes what the Terraform code in `infra/` creates. Status of each part (merged, deployed): see the [README](../README.md#status-2026-12-22).

## 1. Overview

```mermaid
flowchart TB
  subgraph GitHub
    REPO["Repo KC_Serverless"]
    GHA["GitHub Actions - ubuntu-latest"]
    APP["GitHub App for ARC"]
  end

  subgraph PROJ["GCP project kc-serverless-cloudnative-ENV"]
    WIF["WIF pool github / provider github-oidc"]
    DEP["SA gha-deployer"]
    GCS["GCS bucket kc-serverless-cloudnative-ENV-tfstate"]
    SM["Secret Manager arc-github-app-private-key"]
    subgraph VPC["VPC kc-ENV-vpc - subnet kc-ENV-vpc-subnet - europe-west1"]
      subgraph GKE["GKE kc-prod-gke - prod only - europe-west1-b"]
        subgraph SYS["pool system - 1 x e2-medium"]
          ESO["external-secrets"]
          CTRL["ARC controller - arc-systems"]
          LIS["ARC listener"]
        end
        subgraph RUN["pool runners - 0..3 x e2-standard-2 Spot - taint workload=runners"]
          POD["runner pods - kc-runners"]
        end
      end
    end
    NAT["Router kc-ENV-router + NAT kc-ENV-nat"]
  end

  GHA -- "OIDC" --> WIF --> DEP
  DEP -- "plan / apply" --> GKE
  DEP -- "state + lock" --> GCS
  ESO -- "Workload Identity, read 1 secret" --> SM
  ESO -- "K8s Secret arc-github-app" --> LIS
  LIS -- "via NAT, long poll" --> APP
  POD -- "via NAT" --> REPO
  GKE --> NAT
```

## 2. Environments

There are two environments, each in its own GCP project with its own state bucket and its own WIF pool:

| | dev | prod |
|---|---|---|
| GCP project | `kc-serverless-cloudnative-dev` | `kc-serverless-cloudnative-prod` |
| State bucket | `kc-serverless-cloudnative-dev-tfstate` | `kc-serverless-cloudnative-prod-tfstate` |
| State prefixes | `foundation`, `access` | `foundation`, `access` |
| GitHub environment | `dev` | `prod` |
| Region / zone | `europe-west1` / `europe-west1-b` | `europe-west1` / `europe-west1-b` |
| GKE, ESO, ARC (`enable_cluster`) | no (`false`) | yes (`true`) |

Resource names follow `kc-<env>-<name>` (`environment` can only be `dev` or `prod`, enforced by a `validation` block).

The state buckets are versioned, in `EUROPE-WEST1`, with uniform bucket-level access and public access prevention enforced. They are created outside Terraform.

## 3. Terraform stacks

| Stack | Content | Applied by |
|---|---|---|
| `infra/access` | APIs (IAM, IAM Credentials, STS, Resource Manager), WIF pool + OIDC provider, SA `gha-deployer`, its project roles, its access to the state bucket | a project owner, by hand |
| `infra/foundation` | network in both envs; GKE, ESO, ARC in prod only (`enable_cluster`) | CI (`Terraform Deploy` on a tag), or `scripts/infra-up.ps1` |

Each stack uses a `gcs` backend selected with `-backend-config=backends/<env>.hcl` and values from `<env>.tfvars`.

In `infra/foundation`, the Helm provider connects to the cluster created in the same stack: endpoint and CA come from `google_container_cluster.main[0]`, and authentication is the short-lived token of the current Google identity (`data.google_client_config.default`). No kubeconfig file is needed. In dev there is no cluster: `try()` falls back to empty values, which is harmless because no Helm release exists there.

The cluster and everything that runs in it (12 resources in `gke.tf`, `eso.tf`, `arc.tf`) have `count = var.enable_cluster ? 1 : 0`. `enable_cluster` has no default, so each `<env>.tfvars` states it: `false` in dev, `true` in prod. The APIs and the network have no `count` and exist in both environments. The output `cluster_name` is `null` when there is no cluster. `moved.tf` maps the old addresses (`X`) to the new ones (`X[0]`), so a state created before this change is not destroyed and recreated. See [ADR 0009](adr/0009-cluster-in-prod-only.md).

## 4. Network

| Range | dev | prod | Used for |
|---|---|---|---|
| Subnet primary | `10.10.0.0/20` | `10.20.0.0/20` | nodes |
| Secondary `pods` | `10.11.0.0/16` | `10.21.0.0/16` | pod IPs (VPC-native) |
| Secondary `services` | `10.12.0.0/20` | `10.22.0.0/20` | ClusterIP services |

The ranges do not overlap between environments, so a future peering or VPN stays possible.

- **VPC** `kc-<env>-vpc`: custom mode (`auto_create_subnetworks = false`), regional routing.
- **Subnet** `kc-<env>-vpc-subnet` in `europe-west1`, with `private_ip_google_access = true` so private nodes reach Google APIs without a public IP.
- **Cloud Router** `kc-<env>-router` + **Cloud NAT** `kc-<env>-nat`: egress for private nodes and pods (GitHub, image registries). Public IPs are allocated by Google (`AUTO_ONLY`), every range of every subnet is translated, and only translation errors are logged.
- No inbound path from the internet to the nodes.

## 5. GKE

Cluster `kc-<env>-gke`, created only when `enable_cluster = true` (prod):

| Setting | Value | Why |
|---|---|---|
| Location | zone `europe-west1-b` (zonal) | cheaper, see [ADR 0001](adr/0001-zonal-gke-cluster.md) |
| Default node pool | removed at creation, pools managed separately | pools can change without touching the cluster |
| Networking | `VPC_NATIVE`, secondary ranges `pods` / `services` | |
| Private nodes | `enable_private_nodes = true`, `enable_private_endpoint = false` | nodes have no public IP; the control plane endpoint stays reachable, protected by IAM + RBAC |
| Workload Identity | pool `<project_id>.svc.id.goog` | pods use GCP SAs without keys |
| Release channel | `REGULAR` | automatic upgrades |
| Autoscaling profile | `OPTIMIZE_UTILIZATION` | idle nodes are removed faster |
| Monitoring | Google Managed Prometheus enabled | |
| Filestore CSI driver | disabled | frees memory on the system node |
| `deletion_protection` | `false` | `terraform destroy` must work, see [ADR 0006](adr/0006-deletion-protection-off.md) |
| `lifecycle.ignore_changes` | `[node_config]` | avoids a plan that recreates the cluster |

Node pools (both use the SA `kc-<env>-gke-nodes`, `pd-standard` disks, `GKE_METADATA` for Workload Identity, auto-repair and auto-upgrade):

| Pool | Machine | Size | Disk | Label | Taint | Runs |
|---|---|---|---|---|---|---|
| `system` | `e2-medium` | fixed, 1 node | 30 GB | `pool=system` | none | GKE system pods, ESO, ARC controller and listener |
| `runners` | `e2-standard-2`, **Spot** | autoscaled 0..3 | 50 GB | `pool=runners` | `workload=runners:NoSchedule` | runner pods only |

See [ADR 0002](adr/0002-system-pool-e2-medium.md) and [ADR 0003](adr/0003-spot-runners-autoscaled-from-zero.md).

## 6. Secrets: External Secrets Operator

```mermaid
sequenceDiagram
  participant TF as Terraform
  participant ESO as ESO pod - KSA external-secrets
  participant GSA as GCP SA kc-ENV-eso
  participant SM as Secret Manager
  participant K8S as K8s Secret arc-github-app
  TF->>ESO: helm_release eso + arc-github-secret chart
  ESO->>GSA: Workload Identity - iam.workloadIdentityUser
  GSA->>SM: secretAccessor on arc-github-app-private-key only
  SM-->>ESO: private key
  ESO->>K8S: github_app_private_key + app id + installation id
  Note over ESO,K8S: refreshInterval 1h picks up a rotated key
```

- ESO (chart `external-secrets`, version `eso_chart_version`, `3.0.0`) runs in namespace `external-secrets` with KSA `external-secrets`, annotated with the GCP SA `kc-<env>-eso`.
- The local chart `infra/foundation/charts/arc-github-secret` creates:
  - `ClusterSecretStore` `gcp-secret-manager` (provider `gcpsm`, the project of the env, no credentials: pod identity);
  - `ExternalSecret` `arc-github-app` in `arc-runners`, which builds the Secret `arc-github-app` with 3 keys: `github_app_id`, `github_app_installation_id` (static values from tfvars) and `github_app_private_key` (from Secret Manager).
- The Secret Manager secret `arc-github-app-private-key` is created outside Terraform, so the key never enters the Terraform state. See [ADR 0004](adr/0004-eso-instead-of-secret-in-state.md) and [security.md](security.md).

## 7. Self-hosted runners: Actions Runner Controller

```mermaid
sequenceDiagram
  participant GH as GitHub
  participant LIS as ARC listener - system pool
  participant CTRL as ARC controller - system pool
  participant CA as Cluster Autoscaler
  participant RUN as runners pool
  GH->>LIS: job queued with runs-on kc-runners
  LIS->>CTRL: scale the set up
  CTRL->>RUN: create runner pod - 800m CPU, 2Gi
  Note over RUN: no free node, pod stays Pending
  CA->>RUN: add a Spot e2-standard-2 node, up to 3
  RUN->>GH: runner registers and runs the job
  Note over CA,RUN: after the job, the idle node is removed, back to 0
```

- Controller: release `arc` (chart `gha-runner-scale-set-controller`, version `arc_chart_version`, `0.15.1`) in `arc-systems`. It has no toleration, so it lands on the `system` pool.
- Scale set: release `kc-runners` (chart `gha-runner-scale-set`, same version) in `arc-runners`. **The release name is the label used in `runs-on: kc-runners`.**
  - `githubConfigUrl` = the repo URL; `githubConfigSecret` = `arc-github-app` (synced by ESO).
  - `minRunners = 0`, `maxRunners = 6` (3 nodes x 2 runners per node).
  - Runner pods: `nodeSelector pool=runners` + toleration for `workload=runners`, image `ghcr.io/actions/actions-runner:latest`, requests `800m` CPU / `2Gi` memory. With these requests, 2 runners fit on one `e2-standard-2`; a third stays Pending and triggers a new node.
- Terraform order: controller and secret first, then the scale set (`depends_on`).

How to check and test: [runbooks/runners.md](runbooks/runners.md).

## 8. CI/CD flow

```mermaid
flowchart LR
  PR["Pull request to main"] --> CI["Terraform CI - fmt, validate, plan dev + prod"]
  CI --> REV["1 approval + signed commits"]
  REV --> MERGE["squash auto-merge"]
  MERGE --> TAG["admin pushes tag vX.Y.Z"]
  TAG --> DEV["Terraform Deploy - apply dev"]
  DEV --> PRD["apply prod if dev succeeded"]
  MANUAL["workflow_dispatch + typed destroy"] --> DESTROY["Terraform Destroy - one env"]
```

All Terraform workflows run on `ubuntu-latest` and authenticate with WIF as the `gha-deployer` of the GitHub environment. Details: [.github/workflows/README.md](../.github/workflows/README.md).

## 9. Known gaps

- The `access` stack does not codify every role of `gha-deployer`: several were granted by hand. See [security.md](security.md#identities).
- Budgets and the GitHub App private key are created outside Terraform.
- Cluster, ESO and ARC changes cannot be applied in dev before prod: dev has no cluster.
- Both projects still have the auto-created `default` network, which is not managed by Terraform.
- The runner image uses the `latest` tag; both charts are pinned.
