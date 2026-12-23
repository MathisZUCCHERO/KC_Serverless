# Runbook: start and stop an environment

> Français : [infra-up-down.fr.md](infra-up-down.fr.md)

Audience: every team member. Scripts: `scripts/infra-up.ps1`, `scripts/infra-down.ps1` (shared helpers in `scripts/infra-common.ps1`). They work on the `infra/foundation` stack only. In dev it holds the network only; the cluster exists in prod only (`enable_cluster`).

**Rule: start in the morning, stop when you leave.** Only the state bucket stays after `infra-down`.

## Before the first run

```powershell
gcloud auth login
gcloud auth application-default login          # Terraform uses these credentials
gcloud components install gke-gcloud-auth-plugin
```

Needed in `PATH`: `terraform`, `gcloud`, and `kubectl` (for `infra-up`).
If a gcloud configuration named `dev` or `prod` exists, the scripts activate it. In any case they set the project and the ADC quota project from `<env>.tfvars`.

## infra-up.ps1

```powershell
.\scripts\infra-up.ps1                    # dev, asks for confirmation
.\scripts\infra-up.ps1 -AutoApprove       # dev, no prompt (replacements still blocked)
.\scripts\infra-up.ps1 -Env prod          # prod (normally done by CI)
```

| Option | Default | Effect |
|---|---|---|
| `-Env` / `-Environment` | `dev` | `dev` or `prod` |
| `-AutoApprove` | off | no confirmation prompt |
| `-AllowReplace` | off | accept a plan that replaces or deletes resources |
| `-MaxRetries` | `3` | attempts (1 to 10) |
| `-NodeReadyTimeoutSec` | `300` | how long to wait for nodes to be Ready |

What it does:

1. Checks the tools and the Application Default Credentials, targets the project of the env.
2. `terraform init -reconfigure -backend-config=backends/<env>.hcl` (retried on transient errors), then `terraform validate`.
3. `terraform plan -detailed-exitcode -out=tfplan`:
   - no changes: goes straight to the health checks;
   - any **replace or delete**: stops, unless `-AllowReplace`;
   - otherwise asks for confirmation and applies **that exact plan**.
4. On failure: retries transient errors (429, 5xx, timeouts, GKE operation in progress), repairs a crashed provider, offers to release a stale lock **only if it is yours**. Each attempt re-plans.
5. If the env has a cluster (prod): `gcloud container clusters get-credentials`, waits for all nodes `Ready`, shows `kubectl get nodes -L pool`, lists Pending pods. In dev, `cluster_name` is `null`: the script prints `No cluster_name output: skipping cluster checks.` and stops there.

## infra-down.ps1

```powershell
.\scripts\infra-down.ps1                  # dev, asks for confirmation
.\scripts\infra-down.ps1 -AutoApprove     # dev, no prompt
.\scripts\infra-down.ps1 -Env prod -Force # prod: also asks you to type 'prod'
```

| Option | Default | Effect |
|---|---|---|
| `-Env` / `-Environment` | `dev` | `dev` or `prod` |
| `-AutoApprove` | off | no prompt (ignored for prod) |
| `-Force` | off | required for prod |
| `-MaxRetries` | `4` | attempts (1 to 10) |

What it does:

1. Same preflight and init.
2. `terraform plan -destroy`, lists what will be destroyed, asks once.
3. Destroys, with retries: resource still in use (subnet waiting for GKE cleanup) waits 90 s; transient errors wait 60 s x attempt; crash and lock handled as above.
4. Checks: Terraform state empty, `gcloud container clusters list` empty, `gcloud compute instances list` empty, removes the dead kubectl context.

The state bucket and the enabled APIs stay (both free).

## Logs

Each run writes a transcript to `logs/infra-up-<env>-<timestamp>.log` or `logs/infra-down-<env>-<timestamp>.log` (`logs/` is gitignored). The path is printed at the start.

## Symptom → cause → command

| Symptom | Cause | Command |
|---|---|---|
| `'kubectl' not found in PATH` | tool missing, or terminal opened before install | install it, restart the terminal |
| `No Application Default Credentials` | ADC never created or expired | `gcloud auth application-default login` |
| `The plan destroys or replaces resources. Stopping` | the plan contains a replace/delete | read the plan; if intended: `.\scripts\infra-up.ps1 -AllowReplace`. See [Terraform troubleshooting](terraform-troubleshooting.md#the-plan-wants-to-recreate-the-cluster) |
| `get-credentials failed` | `gke-gcloud-auth-plugin` missing | `gcloud components install gke-gcloud-auth-plugin` |
| `Pending pod(s): the system pool may be too small` | pods do not fit on the system node | `kubectl get pods -A --field-selector=status.phase=Pending`, then `kubectl describe pod <name> -n <ns>` |
| `The lock belongs to someone else` | a teammate or CI is running Terraform on this env | wait, or ask them. Never force-unlock |
| `GKE cluster(s) still present` / `VM(s) still present` after down | destroy did not finish | re-run `.\scripts\infra-down.ps1`, then check the console |
| `terraform apply failed ... Partial changes may exist` | non-retryable error mid-apply | fix the cause, re-run: Terraform resumes from the state |
