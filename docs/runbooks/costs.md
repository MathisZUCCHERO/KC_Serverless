# Runbook: costs

> Français : [costs.fr.md](costs.fr.md)

Audience: every team member. The project runs on free credits: the goal is to pay only while someone works.

## What costs money

| Resource | When it costs | Notes |
|---|---|---|
| GKE cluster management fee | as long as the cluster exists | Google gives a free tier for one zonal cluster per billing account, see [GKE pricing](https://cloud.google.com/kubernetes-engine/pricing). Only prod has a cluster (`enable_cluster`) |
| `system` node: 1 x `e2-medium` + 30 GB `pd-standard` | as long as the cluster exists | fixed, always on |
| `runners` nodes: `e2-standard-2` **Spot** + 50 GB `pd-standard` | only while CI jobs run on `kc-runners` | 0 nodes at rest, 3 max |
| Cloud NAT | as long as the NAT exists, plus processed traffic | logs limited to errors |
| Google Managed Prometheus | per metric sample ingested | enabled on the cluster |
| Cloud Logging | above the free allotment | |
| State bucket (GCS), Secret Manager | always | near zero |

The GKE rows (cluster, nodes, Managed Prometheus) apply to prod only. Dev holds the network only: Cloud NAT is its main cost.

Prices change: check the [Google Cloud pricing calculator](https://cloud.google.com/products/calculator) instead of relying on figures in this page.

## Budgets

Created by hand in the billing account (not in Terraform yet, planned in task C1):

| Budget | Scope | Amount | Credits | Alerts |
|---|---|---|---|---|
| `kc-dev-budget` | project dev | 30 EUR | **excluded** | 50 %, 90 %, 100 % of actual spend, 100 % of forecast |
| `kc-prod-budget` | project prod | 30 EUR | **excluded** | 50 %, 90 %, 100 % of actual spend, 100 % of forecast |

Credits are excluded on purpose: with credits included, the spend stays at 0 and the alerts never fire. These budgets therefore show the **real consumption**, even while credits pay for it.

A budget only alerts: it never stops resources. Stopping is our job.

## When to destroy

- **Every evening / end of a work session**: `.\scripts\infra-down.ps1` (dev). It checks that no cluster and no VM is left.
- **Prod**: as soon as it is not needed (after a demo or a test), with the `Terraform Destroy` workflow (`env = prod`, `confirm = destroy`) or `.\scripts\infra-down.ps1 -Env prod -Force`.
- **When a budget alert arrives**: check what is running (below), then destroy what is not needed.

## Check what is running

```powershell
gcloud container clusters list --project=kc-serverless-cloudnative-dev
gcloud compute instances list --project=kc-serverless-cloudnative-dev
gcloud compute routers list --project=kc-serverless-cloudnative-dev
```

Same commands with `kc-serverless-cloudnative-prod`. Everything empty = only the state bucket is billed.

## Symptom → cause → command

| Symptom | Cause | Command |
|---|---|---|
| Budget alert at 50 % early in the month | environment left up overnight | `.\scripts\infra-down.ps1 -Env <env>` (prod: add `-Force`) |
| `runners` nodes always present | a runner pod is stuck, or jobs keep coming | `kubectl get pods -n arc-runners`, cancel the runs with `gh run cancel <run-id>` |
| VMs left after `infra-down` | destroy not finished | re-run `.\scripts\infra-down.ps1`, read the `Verification` section of its output |
