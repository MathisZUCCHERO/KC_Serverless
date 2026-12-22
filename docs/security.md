# Security model

> Français : [security.fr.md](security.fr.md)

Audience: contributors and the evaluator. This page describes the security **as implemented** (code + the few manual settings, read with read-only `gcloud` / `gh` commands on 2026-12-21).

## Principles

- **No long-lived key** anywhere: CI uses Workload Identity Federation, pods use Workload Identity.
- **One identity per use**, with the smallest role and the smallest scope that work.
- **Secrets stay out of Git and out of the Terraform state**: the only secret (GitHub App private key) lives in Secret Manager and is synced into the cluster by ESO.
- **Dev and prod are isolated**: separate projects, separate state buckets, separate WIF pools, separate service accounts.

## Identities

Every identity below exists once per environment (`<env>` = `dev` or `prod`, `<project>` = `kc-serverless-cloudnative-<env>`), except `kc-<env>-gke-nodes`, `kc-<env>-eso` and the Workload Identity binding: they are created only with the cluster, so in prod only (`enable_cluster`).

| Identity | Used by | Role | Scope | Why | Defined in |
|---|---|---|---|---|---|
| `gha-deployer@<project>` | GitHub Actions (Terraform) | `roles/compute.networkAdmin` | project | VPC, subnet, router, NAT | `infra/access` |
| | | `roles/serviceusage.serviceUsageAdmin` | project | enable the APIs used by the stacks | `infra/access` |
| | | `roles/storage.objectAdmin` | state bucket only | read/write the state and its lock | `infra/access` |
| | | `roles/container.admin` | project | create the cluster and node pools; Helm installs through the Kubernetes API | manual |
| | | `roles/iam.serviceAccountAdmin` | project | create `kc-<env>-gke-nodes` / `kc-<env>-eso` and set their IAM (Workload Identity binding) | manual |
| | | `roles/iam.serviceAccountUser` | project | attach the node SA to the node pools | manual |
| | | `roles/resourcemanager.projectIamAdmin` **with condition** `only-grant-node-sa-role` | project | grant `container.defaultNodeServiceAccount` to the node SA, and nothing else | manual |
| | | `roles/secretmanager.admin` | secret `arc-github-app-private-key` only | set the IAM policy of that secret (ESO access) | manual |
| `kc-<env>-gke-nodes@<project>` | GKE nodes (both pools) | `roles/container.defaultNodeServiceAccount` | project | write logs and metrics, pull images. Replaces the default compute SA, which is project Editor | `infra/foundation/gke.tf` |
| `kc-<env>-eso@<project>` | ESO pods (KSA `external-secrets/external-secrets`) | `roles/secretmanager.secretAccessor` | secret `arc-github-app-private-key` only | read the ARC private key, no other secret | `infra/foundation/eso.tf` |
| KSA `external-secrets` (namespace `external-secrets`) | ESO | `roles/iam.workloadIdentityUser` on `kc-<env>-eso` | that SA only | Workload Identity link | `infra/foundation/eso.tf` |
| GitHub App (ARC) | ARC listener and runners | GitHub App permissions | this repository (installation) | register runners, receive jobs | GitHub (manual) |

"Manual" means granted with `gcloud`, not yet in Terraform (planned in the `infra/access` stack, task C1).

### The condition on `projectIamAdmin`

`projectIamAdmin` alone would let the deployer grant itself `roles/owner`. The binding carries this IAM condition:

```text
title:      only-grant-node-sa-role
expression: api.getAttribute('iam.googleapis.com/modifiedGrantsByRole', []).hasOnly(['roles/container.defaultNodeServiceAccount'])
```

The deployer can only add or remove bindings of `roles/container.defaultNodeServiceAccount`: exactly what `google_project_iam_member.gke_nodes_default` needs.

## Workload Identity Federation (CI to GCP)

Defined in `infra/access/main.tf`:

1. Pool `github` and OIDC provider `github-oidc`, issuer `https://token.actions.githubusercontent.com`.
2. Attribute mapping: `google.subject = assertion.sub`, `attribute.repository`, `attribute.environment`.
3. **Attribute condition**: `assertion.repository == "MathisZUCCHERO/KC_Serverless"`. A token from any other repository is rejected.
4. `gha-deployer` grants `roles/iam.workloadIdentityUser` to `principalSet://…/attribute.environment/<env>` only. **A job can impersonate the deployer of an environment only if it declares `environment: <env>`.**
5. Workflows use `google-github-actions/auth@v2` with the GitHub environment variables `WIF_PROVIDER` and `DEPLOYER_SA`. No GCP key is stored in GitHub (no repository secret exists).

The dev and prod pools are in different projects: a token accepted by dev gives nothing in prod.

## Workload Identity (pods to GCP)

- The cluster has `workload_pool = <project>.svc.id.goog`, and both node pools use `GKE_METADATA`, so pods cannot read the node SA credentials from the metadata server.
- Only ESO uses it today: KSA `external-secrets/external-secrets` is annotated `iam.gke.io/gcp-service-account = kc-<env>-eso@…`.
- Runner pods have no GCP identity. A workflow running on `kc-runners` that needs GCP must authenticate with WIF like on `ubuntu-latest`.

## Secrets: Secret Manager + ESO

- One secret per project: `arc-github-app-private-key` (automatic replication), created by hand. One private key of the GitHub App per environment.
- The key never goes through Terraform: Terraform only knows the secret **name** (`arc_private_key_secret_id`). See [ADR 0004](adr/0004-eso-instead-of-secret-in-state.md).
- ESO builds the Kubernetes Secret `arc-github-app` (namespace `arc-runners`) and refreshes it every hour, so a rotated key is picked up without a deploy.
- The GitHub App ID and installation ID are public identifiers, so they are in `<env>.tfvars`.

### Create or rotate the key

1. GitHub > the App settings > Private keys > Generate a private key (a `.pem` downloads).
2. Store it as a new version (create the secret only the first time):
   ```powershell
   gcloud secrets create arc-github-app-private-key --replication-policy=automatic --project=kc-serverless-cloudnative-<env>
   gcloud secrets versions add arc-github-app-private-key --data-file=<path-to.pem> --project=kc-serverless-cloudnative-<env>
   ```
3. Delete the local `.pem` (`*.pem` is gitignored, but do not keep it), then revoke the old key in the App settings once ESO has synced (within 1 h).

## Git and GitHub

- Signed commits required on `main`, 1 approving review, required checks (ruleset Protect Main).
- `v*` tags can only be created or deleted by admins (ruleset Protect Release). A tag deploys prod, so this is the prod gate.
- GitHub environments `dev` and `prod` have no protection rules.
- `.gitignore` excludes states, plans, `*.tfvars` with secrets (`*.secret.tfvars`, `*.auto.tfvars`), keys (`*.pem`, `*.key`, `*-key.json`, `credentials*.json`…), kubeconfigs and `.env` files.

## Public or private

| Item | Exposure |
|---|---|
| GitHub repository | **public** |
| GKE nodes | private (no public IP); egress through Cloud NAT only |
| GKE control plane endpoint | public endpoint, access protected by Google IAM + Kubernetes RBAC |
| Cloud NAT IPs | public, outbound only |
| State buckets | private: uniform bucket-level access, public access prevention enforced, versioned |
| Secret Manager | private, IAM per secret |
| ARC | outbound only: the listener polls GitHub, nothing listens for inbound traffic |

## Open points for the team

- `docs/gitflow.md` said the repo was private (GitHub Pro), but it is **public**. On a public repo, environment required reviewers are available: prod could get a required reviewer on top of the tag ruleset.
- **Self-hosted runners on a public repo**: a fork PR can add a workflow with `runs-on: kc-runners`. The fork PR approval policy is `first_time_contributors`, so only first-time contributors need approval. Options: approval for all outside collaborators, or make the repo private.
- `roles/secretmanager.admin` on the secret also lets the deployer read the key. Only `setIamPolicy` is needed: a custom role would be narrower.
- The GitHub environment variable `PROJECT_ID` exists but no workflow uses it.
- The default network of both projects (`default`, with its default firewall rules) is not used and not managed by Terraform.
