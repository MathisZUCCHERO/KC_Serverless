<#
.SYNOPSIS
    Starts the infrastructure of an environment (network + GKE) and checks it is healthy.

.DESCRIPTION
    1. Preflight: tools, credentials, gcloud aligned on the target project
    2. terraform init on the right backend (no dev/prod mix-up possible)
    3. terraform plan saved to a file, then analysed:
         - nothing to do        -> skip to health checks
         - replace/delete found -> STOP (unless -AllowReplace)
    4. terraform apply of that exact plan, with retries on transient errors
       (quota/5xx/timeouts, ongoing GKE operation, crashed provider, stale lock)
    5. kubectl credentials, wait for nodes Ready, report Pending pods

.EXAMPLE
    .\scripts\infra-up.ps1                    # dev, asks for confirmation
    .\scripts\infra-up.ps1 -AutoApprove       # dev, no prompt (still blocks replacements)
    .\scripts\infra-up.ps1 -Env prod          # prod (normally done by CI)
#>
[CmdletBinding()]
param(
    [Alias('Env')][ValidateSet('dev', 'prod')][string]$Environment = 'dev',
    [switch]$AutoApprove,
    [switch]$AllowReplace,              # explicitly accept replacements/deletions in the plan
    [ValidateRange(1, 10)][int]$MaxRetries = 3,
    [int]$NodeReadyTimeoutSec = 300
)

. (Join-Path $PSScriptRoot 'infra-common.ps1')

$stackDir = Get-StackDir 'foundation'
$tfvars   = "$Environment.tfvars"
$planFile = 'tfplan'
$exitCode = 0

Start-InfraLog "infra-up-$Environment"
Push-Location $stackDir
try {
    # -----------------------------------------------------------------------
    Write-Step "Preflight ($Environment)"
    Assert-Tools @('terraform', 'gcloud', 'kubectl')
    Assert-GcloudAuth
    $projectId = Get-TfvarsValue $tfvars 'project_id'
    $zone      = Get-TfvarsValue $tfvars 'zone'
    Set-GcloudTarget -Environment $Environment -ProjectId $projectId

    Initialize-Tf -Environment $Environment -MaxRetries $MaxRetries

    $validate = Invoke-Native -File 'terraform' -Arguments @('validate', '-no-color')
    if ($validate.ExitCode -ne 0) { Write-Fail "terraform validate failed: fix the code first."; exit 1 }

    # -----------------------------------------------------------------------
    # Plan + apply loop. We re-plan on every attempt: after a partial apply,
    # an old plan file is stale and Terraform would refuse it anyway.
    $applied = $false
    :attempts for ($attempt = 1; $attempt -le $MaxRetries; $attempt++) {
        Write-Step "terraform plan - attempt $attempt/$MaxRetries"
        # -detailed-exitcode: 0 = no changes, 1 = error, 2 = changes present
        $plan = Invoke-Native -File 'terraform' -Arguments @(
            'plan', '-input=false', '-no-color', '-detailed-exitcode', "-var-file=$tfvars", "-out=$planFile"
        )

        if ($plan.ExitCode -eq 0) { Write-Ok "Infrastructure already up to date"; $applied = $true; break attempts }

        if ($plan.ExitCode -eq 1) {
            $kind = Get-TfErrorKind $plan.Output
            if ($kind -eq 'Lock'  -and (Resolve-TfLock $plan.Output -NonInteractive:$AutoApprove)) { continue attempts }
            if ($kind -eq 'Crash' -and (Repair-TfProviders $Environment)) { continue attempts }
            if ($kind -eq 'Transient' -and $attempt -lt $MaxRetries) {
                Write-Warn "Transient error during plan, retrying in 30s..."; Start-Sleep -Seconds 30; continue attempts
            }
            Write-Fail "terraform plan failed ($kind). See output above."
            $exitCode = 1; break attempts
        }

        # Changes present: guard against destructive surprises
        $summary = Get-TfPlanSummary $planFile
        Show-TfPlanSummary $summary
        if (($summary.Replace.Count + $summary.Delete.Count) -gt 0 -and -not $AllowReplace) {
            Write-Fail "The plan destroys or replaces resources. Stopping to protect the infra."
            Write-Info "Read the plan above. If it is intended, re-run with -AllowReplace."
            $exitCode = 1; break attempts
        }
        if (-not (Confirm-Action "Apply this plan to '$Environment'?" -AutoApprove:$AutoApprove)) {
            Write-Warn "Cancelled by user."; $exitCode = 1; break attempts
        }

        Write-Step "terraform apply - attempt $attempt/$MaxRetries (GKE creation can take ~10 min)"
        $apply = Invoke-Native -File 'terraform' -Arguments @('apply', '-input=false', '-no-color', $planFile)
        if ($apply.ExitCode -eq 0) { Write-Ok "Apply complete"; $applied = $true; break attempts }

        $kind = Get-TfErrorKind $apply.Output
        switch ($kind) {
            'Lock'      { if (Resolve-TfLock $apply.Output -NonInteractive:$AutoApprove) { continue attempts } }
            'Crash'     { if (Repair-TfProviders $Environment) { continue attempts } }
            'Transient' {
                if ($attempt -lt $MaxRetries) {
                    $wait = 60 * $attempt
                    Write-Warn "Transient error (quota, 5xx, ongoing operation...). Retrying in ${wait}s."
                    Start-Sleep -Seconds $wait
                    continue attempts
                }
            }
        }
        Write-Fail "terraform apply failed ($kind). Partial changes may exist: the next run will resume from the state."
        $exitCode = 1; break attempts
    }

    if (-not $applied) { exit 1 }

    # -----------------------------------------------------------------------
    Write-Step "Cluster health"
    $clusterName = Get-TfOutput 'cluster_name'
    if (-not $clusterName) { Write-Warn "No cluster_name output: skipping cluster checks."; exit $exitCode }

    $creds = Invoke-Native -File 'gcloud' -Arguments @(
        'container', 'clusters', 'get-credentials', $clusterName, "--zone=$zone", "--project=$projectId"
    ) -Quiet
    if ($creds.ExitCode -ne 0) {
        Write-Fail "get-credentials failed. Is gke-gcloud-auth-plugin installed? (gcloud components install gke-gcloud-auth-plugin)"
        exit 1
    }
    Write-Ok "kubectl now targets $clusterName"

    # Wait until every node reports Ready
    $deadline = (Get-Date).AddSeconds($NodeReadyTimeoutSec)
    $ready = $false
    while ((Get-Date) -lt $deadline) {
        $nodes = Invoke-Native -File 'kubectl' -Arguments @('get', 'nodes', '--no-headers') -Quiet
        $lines = @($nodes.Output -split "`n" | Where-Object { $_.Trim() })
        if ($nodes.ExitCode -eq 0 -and $lines.Count -gt 0 -and -not ($lines | Where-Object { $_ -notmatch '\sReady\s' })) {
            $ready = $true; break
        }
        Write-Info "Waiting for nodes to be Ready..."
        Start-Sleep -Seconds 15
    }
    if ($ready) { Write-Ok "All nodes Ready" } else { Write-Warn "Nodes not all Ready after ${NodeReadyTimeoutSec}s" }
    Invoke-Native -File 'kubectl' -Arguments @('get', 'nodes', '-L', 'pool') | Out-Null

    $pending = Invoke-Native -File 'kubectl' -Arguments @(
        'get', 'pods', '-A', '--field-selector=status.phase=Pending', '--no-headers'
    ) -Quiet
    $pendingLines = @($pending.Output -split "`n" | Where-Object { $_.Trim() -and $_ -notmatch 'No resources found' })
    if ($pendingLines.Count -gt 0) {
        Write-Warn "$($pendingLines.Count) Pending pod(s): the system pool may be too small"
        $pendingLines | ForEach-Object { Write-Info $_ }
    }
    else { Write-Ok "No Pending pods" }

    Write-Step "Done"
    Write-Ok "'$Environment' is up. Remember: .\scripts\infra-down.ps1 -Env $Environment when you stop working."
}
finally {
    Remove-Item $planFile -ErrorAction SilentlyContinue
    Pop-Location
    Stop-Transcript -ErrorAction SilentlyContinue | Out-Null
}
exit $exitCode
