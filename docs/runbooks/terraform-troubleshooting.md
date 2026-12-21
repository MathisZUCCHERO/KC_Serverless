# Runbook: Terraform troubleshooting

> Français : [terraform-troubleshooting.fr.md](terraform-troubleshooting.fr.md)

Audience: contributors. Commands run from `infra/foundation` unless stated otherwise.

## State lock

**Symptom**: `Error acquiring the state lock`, with `ID`, `Who`, `Operation`.

**Cause**: another Terraform run holds the lock on the GCS state (teammate, CI, or a run of yours that crashed or was interrupted).

**Command**:

1. Read `Who`. If it is a teammate or CI (`runner@…`), **wait**. CI jobs use `-lock-timeout=5m`.
2. Only if the lock is yours and no Terraform process of yours is still running:
   ```powershell
   Get-Process terraform* -ErrorAction SilentlyContinue   # must return nothing
   terraform force-unlock <LOCK_ID>
   ```
`infra-up.ps1` / `infra-down.ps1` do this check for you: they only offer `force-unlock` when `Who` contains your computer name, and always ask first.

## Provider crash

**Symptom**: `TERRAFORM CRASH`, `panic:`, or `Plugin did not respond`.

**Cause**: the provider process died (often after an interrupted run), or a broken provider download.

**Command** (what the scripts do automatically):

```powershell
Get-Process 'terraform-provider-*' -ErrorAction SilentlyContinue | Stop-Process -Force
Remove-Item -Recurse -Force .terraform\providers
terraform init -input=false -backend-config=backends/dev.hcl
```

Then check the lock (above): a crash can leave one behind.

## `-reconfigure` versus `-migrate-state`

**Symptom**: `Backend configuration changed` after switching between `backends/dev.hcl` and `backends/prod.hcl`.

**Cause**: `.terraform/` remembers the last backend used.

**Command**: always

```powershell
terraform init -reconfigure -backend-config=backends/prod.hcl
```

`-reconfigure` forgets the previous backend and reads the state of the new one. **Never answer "yes" to a state copy and never use `-migrate-state` to switch env**: it would copy the dev state into the prod bucket, and the next apply in prod would act on dev's resources.

After switching, always use the matching `-var-file=<env>.tfvars`.

## The plan wants to recreate the cluster

**Symptom**: `google_container_cluster.main must be replaced`, often with `# forces replacement` on a `node_config` attribute.

**Cause**: `node_config` on the cluster only describes the temporary default pool, deleted right after creation. Without care, GKE reports a different value and Terraform wants to recreate the whole cluster.

**Fix in place**: `lifecycle { ignore_changes = [node_config] }` in `gke.tf`. See [ADR 0006](../adr/0006-deletion-protection-off.md).

**If it still happens**:

1. Find the attribute marked `# forces replacement` in the plan.
2. If it is a real change (zone, network, private cluster settings…), recreating is expected: plan it, run `.\scripts\infra-up.ps1 -AllowReplace` on dev first.
3. If it is noise from GKE, add that attribute to `ignore_changes` in a PR and explain why.

`infra-up.ps1` stops on any replace/delete, so this never happens by surprise from the script.

## `fmt` fails in CI

**Symptom**: the `Format check` job fails on `terraform fmt -check -recursive infra`.

**Command** (from the repo root):

```powershell
terraform fmt -recursive infra
git add infra
git commit -S -m "style(foundation): terraform fmt"
git push
```

Use the same major Terraform version as the CI (`1.17.3`), so both format the same way.

## Destroy fails: resource in use

**Symptom**: `resourceInUseByAnotherResource` / `is already being used by` on the subnet or the VPC.

**Cause**: GKE is still cleaning up its own resources after the cluster deletion.

**Command**: wait a few minutes and re-run `.\scripts\infra-down.ps1` (the script already waits 90 s and retries).

## CI plan fails with permission denied

**Symptom**: `Error 403` / `Permission ... denied` in `Plan (<env>)` or `Apply <env>`.

**Cause**: the code uses a resource type the `gha-deployer` SA has no role for. Several of its roles were granted by hand (see [security.md](../security.md#identities)).

**Command** (read-only, to see what the deployer has):

```powershell
gcloud projects get-iam-policy kc-serverless-cloudnative-dev --flatten="bindings[].members" --filter="bindings.members:gha-deployer@" --format="table(bindings.role,bindings.condition.title)"
```

Adding a role is a security change: discuss it in the PR and record it in `docs/security.md`.
