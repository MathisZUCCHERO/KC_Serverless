# Contributing

> Français : [CONTRIBUTING.fr.md](CONTRIBUTING.fr.md)

Audience: anyone who pushes code to this repository.

## 1. GitFlow

- `main` is protected and reflects what is deployed. Direct pushes are not possible.
- Work goes on a short-lived branch, one per change: `feature/<topic>` (existing examples: `feature/c02-vpc-subnet-backend`, `feature/c03-cicd`, `feature/c04-kube`) or `docs/<topic>`.
- Every change reaches `main` through a pull request.
- A release is a tag `vX.Y.Z` (semver) on `main`. It deploys dev, then prod.

### What GitHub enforces

Ruleset **Protect Main** (default branch):

- no deletion, no force-push;
- pull request with **1 approving review**;
- **signed commits** required;
- required status checks: `Format check`, `Plan (dev)`, `Plan (prod)`.

Ruleset **Protect Release** (tags `refs/tags/v*`): creating or deleting a `v*` tag is reserved to repository admins.
Reason given when it was set up: on a private repo with GitHub Pro, "required reviewers" on environments are not available, so prod is protected by limiting who can tag. The repository is now **public**, which makes environment reviewers available: see [security.md](docs/security.md#open-points-for-the-team).

### Auto-merge

The `Enable auto-merge` workflow turns on **squash auto-merge** (and branch deletion) on every non-draft PR when it is opened.
The PR merges by itself as soon as it is approved and the checks are green.
**If your PR is not ready, open it as a draft** (`gh pr create --draft`).

## 2. Commits

### Conventional Commits

`<type>(<scope>): <summary>`, for example (taken from the history):

```text
feat(foundation): add VPC, subnet and GCS remote backend
feat(arc): add ARC controller and runner scale set configurations with smoke test workflow
style(foundation): terraform fmt
chore: bootstrap repository
docs(readme): add root README
```

Common types: `feat`, `fix`, `docs`, `style`, `refactor`, `chore`, `ci`.
Code comments are written in English.

### Signed commits (GPG) on Windows

1. Install GnuPG (for example Gpg4win) or use the one shipped with Git for Windows.
2. Create a key, using the e-mail of your GitHub account:
   ```powershell
   gpg --full-generate-key
   ```
3. Find the key ID (the part after `rsa4096/` or `ed25519/` on the `sec` line):
   ```powershell
   gpg --list-secret-keys --keyid-format=long
   ```
4. Add the public key to GitHub (Settings > SSH and GPG keys > New GPG key):
   ```powershell
   gpg --armor --export <KEY_ID>
   ```
5. Configure Git:
   ```powershell
   git config --global user.signingkey <KEY_ID>
   git config --global commit.gpgsign true
   git config --global tag.gpgsign true
   # Only if Git does not find gpg: point it to the gpg.exe you installed
   where.exe gpg
   git config --global gpg.program "<full path printed by where.exe>"
   ```
6. Check: `git log --show-signature -1` must show `Good signature`, and GitHub must show **Verified**.

Never commit the exported private key: `*.gpg` and `*.asc` are already in `.gitignore`.

## 3. Before pushing

From the repository root:

```powershell
# Formatting (the CI runs: terraform fmt -check -recursive infra)
terraform fmt -recursive infra

# Validate + plan the foundation stack on the right environment
cd infra/foundation
terraform init -reconfigure -backend-config=backends/dev.hcl
terraform validate
terraform plan -var-file=dev.tfvars

# If you changed the local chart
helm lint charts/arc-github-secret
```

- Always pair `backends/<env>.hcl` with `<env>.tfvars`. Use `-reconfigure` (never `-migrate-state`) when switching environment: see [Terraform troubleshooting](docs/runbooks/terraform-troubleshooting.md).
- Read the plan. Any `must be replaced` / `destroy` line must be explained in the PR.
- Prod is normally applied by CI on a tag. `.\scripts\infra-up.ps1 -Env prod` exists, but only use it for exceptions.

The `infra/access` stack has no workflow. It is applied by hand by a project owner (`terraform init -backend-config=backends/<env>.hcl`, then `terraform plan/apply -var-file=<env>.tfvars`).

## 4. What the CI does on a PR

Workflow `Terraform CI` (`.github/workflows/terraform-ci.yml`), on every PR to `main`:

| Check | What it runs | When it fails |
|---|---|---|
| `Format check` | `terraform fmt -check -recursive infra` | run `terraform fmt -recursive infra` and push |
| `Plan (dev)` / `Plan (prod)` | WIF auth as `gha-deployer` of the env, then in `infra/foundation`: `init -backend-config=backends/<env>.hcl`, `validate`, `plan -lock-timeout=5m -var-file=<env>.tfvars` | open the job log; the error is in the step that failed |

- The two plans run in parallel (`fail-fast: false`), so one environment failing does not hide the other.
- The plan is only shown in the job log (Checks tab > `Plan (<env>)` > step `terraform plan`). It is not posted as a PR comment yet.
- Only `infra/foundation` is planned. Changes to `infra/access` are not checked by the CI.
- `Plan (<env>)` waits up to 5 min for the state lock. If someone is applying the same env, the job may fail on the lock: re-run it later.

See [.github/workflows/README.md](.github/workflows/README.md) for all workflows.

## 5. Release

```powershell
git switch main
git pull
git tag -s v0.2.0 -m "v0.2.0"
git push origin v0.2.0
```

Admins only (ruleset Protect Release). The `Terraform Deploy` workflow applies dev, then prod if dev succeeded. Two deployments never run at the same time (`concurrency: terraform-deploy`).

## 6. Definition of Done

A change is done when:

- [ ] it is on a branch with signed Conventional Commits;
- [ ] `terraform fmt -recursive infra` makes no change, `terraform validate` passes;
- [ ] the plan was read on dev **and** prod, and every replace/destroy is explained in the PR;
- [ ] the CI is green (`Format check`, `Plan (dev)`, `Plan (prod)`) and one teammate approved;
- [ ] the docs that describe the changed code are updated (README, architecture, security, runbooks, ADR if a decision was made), in both `.md` and `.fr.md`;
- [ ] no secret, key or state file is committed;
- [ ] if you started an environment to test, you stopped it (`.\scripts\infra-down.ps1`).
