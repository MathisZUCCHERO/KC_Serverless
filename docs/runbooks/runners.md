# Runbook: self-hosted runners (ARC)

> Français : [runners.fr.md](runners.fr.md)

Audience: contributors. How the runners work: [architecture.md](../architecture.md#7-self-hosted-runners-actions-runner-controller).

## Golden rule: foundation workflows stay on `ubuntu-latest`

`Terraform CI`, `Terraform Deploy` and `Terraform Destroy` create, change and destroy the cluster that hosts `kc-runners`. If they ran on `kc-runners`:

- with the cluster down, they would wait forever for a runner and could never bring it back up;
- `Terraform Destroy` would delete the node it is running on, in the middle of the job.

So these workflows always use `runs-on: ubuntu-latest`. Only other workflows may use `kc-runners`.

## Check that ARC is healthy

The runners live in prod only (dev has no cluster). The prod cluster must be up (CI on a tag, or `.\scripts\infra-up.ps1 -Env prod`) and kubectl pointed at it: the script does `get-credentials`, otherwise run `gcloud container clusters get-credentials kc-prod-gke --zone=europe-west1-b --project=kc-serverless-cloudnative-prod`.

```powershell
# Controller + listener, on the system pool
kubectl get pods -n arc-systems -o wide

# Scale set and its runners
kubectl get autoscalingrunnersets -n arc-runners
kubectl get ephemeralrunners -n arc-runners

# GitHub App credentials synced by ESO (status must be SecretSynced)
kubectl get externalsecret -n arc-runners
kubectl get secret arc-github-app -n arc-runners

# Nodes per pool
kubectl get nodes -L pool
```

Expected at rest: one controller pod `arc-gha-rs-controller-…` and one listener pod `kc-runners-…-listener` in `arc-systems`, both on a `pool=system` node, no runner pod, no `runners` node.

## Run the smoke test

Workflow `runner-smoke-test` (manual). Inputs: `runner` (`kc-runners` or `ubuntu-latest`), `jobs` (number of parallel jobs, default 1), `duration` (seconds per job, default 60).

```powershell
gh workflow run runner-smoke-test.yml -f runner=kc-runners -f jobs=1 -f duration=60
gh run watch
```

A `workflow_dispatch` workflow can only be started once its file is on the default branch: `runner-smoke-test` is on `main` since PR #3.

Watch the scaling in a second terminal:

```powershell
kubectl get nodes -L pool -w
kubectl get pods -n arc-runners -o wide -w
```

With `jobs=5`: runner pods appear, the `runners` pool grows to 3 nodes (2 runners per node, the 5th and 6th slots on the 3rd node), then goes back to 0 once the jobs end and the nodes are idle.

## Switching runners with `vars.RUNNER`

> Not implemented yet (tasks C4 and F4). No workflow reads `vars.RUNNER` and the variable does not exist.

What is planned: non-foundation workflows use `runs-on: ${{ inputs.runner || vars.RUNNER || 'ubuntu-latest' }}`, `infra-down.ps1` sets `RUNNER=ubuntu-latest` after a destroy, and `infra-up.ps1` sets `RUNNER=kc-runners` once the scale set is ready. Until then, `runner-smoke-test` chooses its runner through its `runner` input.

## Symptom → cause → command

| Symptom | Cause | Command |
|---|---|---|
| Job stuck on "Waiting for a runner to pick up this job" | cluster down, or listener not running | `kubectl get pods -n arc-systems`; if the cluster is down: `.\scripts\infra-up.ps1 -Env prod`, or re-run the job on `ubuntu-latest` |
| Same, with ARC healthy | `runs-on` does not match the scale set name | the label must be exactly `kc-runners` (name of the Helm release) |
| Listener pod missing or crashing | Secret `arc-github-app` missing or wrong | `kubectl describe externalsecret arc-github-app -n arc-runners`, then `kubectl logs -n arc-systems deploy/arc-gha-rs-controller` |
| ExternalSecret not synced (`SecretSyncedError`) | ESO cannot read Secret Manager: secret missing, no version, or IAM binding missing | `gcloud secrets versions list arc-github-app-private-key --project=kc-serverless-cloudnative-<env>`, `kubectl logs -n external-secrets deploy/external-secrets` |
| Runner pod Pending for a long time | pool at its max of 3 nodes, or no Spot capacity in the zone | `kubectl describe pod <runner-pod> -n arc-runners` (Events) |
| Job fails mid-run, node disappeared | Spot node preempted | re-run the job (Spot trade-off, see [ADR 0003](../adr/0003-spot-runners-autoscaled-from-zero.md)) |
| `runners` node stays after the jobs | the autoscaler waits before removing an idle node | wait a few minutes; `kubectl get pods -n arc-runners` must be empty |
