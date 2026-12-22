# scripts

> Français : [README.fr.md](README.fr.md)

PowerShell scripts to start and stop an environment safely, so the team only pays while it works.

| File | Role |
|---|---|
| `infra-up.ps1` | init, validate, plan, guarded apply of `infra/foundation`, then kubectl credentials and cluster health checks (prod only: dev has no cluster) |
| `infra-down.ps1` | plan -destroy, confirmed destroy with retries, then checks that nothing billable is left |
| `infra-common.ps1` | shared helpers, dot-sourced by both scripts (not meant to be run directly) |

## Usage

```powershell
.\scripts\infra-up.ps1                      # dev
.\scripts\infra-up.ps1 -AutoApprove         # dev, no prompt
.\scripts\infra-down.ps1                    # dev
.\scripts\infra-down.ps1 -Env prod -Force   # prod
```

All options, what each step checks and common errors: [docs/runbooks/infra-up-down.md](../docs/runbooks/infra-up-down.md).

## Notes for contributors

- Keep the files **ASCII-only**: Windows PowerShell 5.1 reads BOM-less files as ANSI.
- Native commands go through `Invoke-Native`, which streams the output and returns it, so errors can be classified by `Get-TfErrorKind` (`Crash`, `Lock`, `InUse`, `Transient`, `Fatal`).
- Each run writes a transcript to `logs/` (gitignored).
