<#
.SYNOPSIS
    Destroys the infrastructure of an environment so nothing is billed while nobody works.

.DESCRIPTION
    1. Preflight + terraform init on the right backend
    2. terraform plan -destroy, summary, confirmation
       (prod requires -Force AND typing the environment name)
    3. Destroy with retries:
         - resource still in use (e.g. subnet waiting for GKE cleanup) -> wait and retry
         - transient errors / ongoing GKE operation                   -> wait and retry
         - crashed provider / stale lock (yours)                        -> repair and retry
    4. Verification: empty state, no cluster or VM left, kubectl context removed

    What stays (by design): the Terraform state bucket and enabled APIs (both free).

.EXAMPLE
    .\scripts\infra-down.ps1                  # dev, asks for confirmation
    .\scripts\infra-down.ps1 -AutoApprove     # dev, no prompt
    .\scripts\infra-down.ps1 -Env prod -Force # prod (extra confirmation required)
#>
[CmdletBinding()]
param(
    [Alias('Env')][ValidateSet('dev', 'prod')][string]$Environment = 'dev',
    [switch]$AutoApprove,
    [switch]$Force,                     # required for prod
    [ValidateRange(1, 10)][int]$MaxRetries = 4
)

. (Join-Path $PSScriptRoot 'infra-common.ps1')

$stackDir = Get-StackDir 'foundation'
$tfvars   = "$Environment.tfvars"
$planFile = 'tfplan-destroy'
$exitCode = 0

# Prod safety: explicit flag + typed confirmation, never auto-approved
if ($Environment -eq 'prod') {
    if (-not $Force) { Write-Fail "Destroying prod requires -Force."; exit 1 }
    $typed = Read-Host "    You are about to DESTROY PROD. Type 'prod' to continue"
    if ($typed -ne 'prod') { Write-Warn "Cancelled."; exit 1 }
    $AutoApprove = $false
}

Start-InfraLog "infra-down-$Environment"
Push-Location $stackDir
try {
    # -----------------------------------------------------------------------
    Write-Step "Preflight ($Environment)"
    Assert-Tools @('terraform', 'gcloud')
    Assert-GcloudAuth
    $projectId = Get-TfvarsValue $tfvars 'project_id'
    Set-GcloudTarget -Environment $Environment -ProjectId $projectId

    Initialize-Tf -Environment $Environment -MaxRetries $MaxRetries

    # Capture the cluster name before destroying (to clean the kubectl context afterwards)
    $clusterName = Get-TfOutput 'cluster_name'

    # -----------------------------------------------------------------------
    $destroyed = $false
    $confirmed = $false
    :attempts for ($attempt = 1; $attempt -le $MaxRetries; $attempt++) {
        Write-Step "terraform plan -destroy - attempt $attempt/$MaxRetries"
        $plan = Invoke-Native -File 'terraform' -Arguments @(
            'plan', '-destroy', '-input=false', '-no-color', '-detailed-exitcode', "-var-file=$tfvars", "-out=$planFile"
        )

        if ($plan.ExitCode -eq 0) { Write-Ok "Nothing left to destroy"; $destroyed = $true; break attempts }

        if ($plan.ExitCode -eq 1) {
            $kind = Get-TfErrorKind $plan.Output
            if ($kind -eq 'Lock'  -and (Resolve-TfLock $plan.Output -NonInteractive:$AutoApprove)) { continue attempts }
            if ($kind -eq 'Crash' -and (Repair-TfProviders $Environment)) { continue attempts }
            if ($kind -eq 'Transient' -and $attempt -lt $MaxRetries) {
                Write-Warn "Transient error during plan, retrying in 30s..."; Start-Sleep -Seconds 30; continue attempts
            }
            Write-Fail "terraform plan -destroy failed ($kind)."
            $exitCode = 1; break attempts
        }

        $summary = Get-TfPlanSummary $planFile
        Write-Info ("{0} resource(s) will be destroyed in '{1}' ({2})" -f `
            ($summary.Delete.Count + $summary.Replace.Count), $Environment, $projectId)
        $summary.Delete | ForEach-Object { Write-Info "  - $_" }

        # Ask once; retries after a confirmed destroy don't ask again
        if (-not $confirmed) {
            if (-not (Confirm-Action "Destroy all of the above in '$Environment'?" -AutoApprove:$AutoApprove)) {
                Write-Warn "Cancelled by user."; $exitCode = 1; break attempts
            }
            $confirmed = $true
        }

        Write-Step "terraform apply (destroy) - attempt $attempt/$MaxRetries (GKE deletion can take ~5-10 min)"
        $apply = Invoke-Native -File 'terraform' -Arguments @('apply', '-input=false', '-no-color', $planFile)
        if ($apply.ExitCode -eq 0) { Write-Ok "Destroy complete"; $destroyed = $true; break attempts }

        $kind = Get-TfErrorKind $apply.Output
        switch ($kind) {
            'InUse' {
                # Typical: subnet/VPC still referenced while GKE finishes deleting its resources
                if ($attempt -lt $MaxRetries) {
                    Write-Warn "A resource is still in use (GKE cleanup in progress). Waiting 90s, then retrying."
                    Start-Sleep -Seconds 90; continue attempts
                }
            }
            'Lock'      { if (Resolve-TfLock $apply.Output -NonInteractive:$AutoApprove) { continue attempts } }
            'Crash'     { if (Repair-TfProviders $Environment) { continue attempts } }
            'Transient' {
                if ($attempt -lt $MaxRetries) {
                    $wait = 60 * $attempt
                    Write-Warn "Transient error. Retrying in ${wait}s."
                    Start-Sleep -Seconds $wait; continue attempts
                }
            }
        }
        Write-Fail "Destroy failed ($kind). Some resources may remain: re-run this script, or check the console."
        $exitCode = 1; break attempts
    }

    # -----------------------------------------------------------------------
    Write-Step "Verification (billable leftovers)"
    $state = Invoke-Native -File 'terraform' -Arguments @('state', 'list') -Quiet
    $stateLines = @($state.Output -split "`n" | Where-Object { $_.Trim() })
    if ($stateLines.Count -eq 0) { Write-Ok "Terraform state is empty" }
    else { Write-Warn "Still in state:"; $stateLines | ForEach-Object { Write-Info $_ } }

    $clusters = Invoke-Native -File 'gcloud' -Arguments @(
        'container', 'clusters', 'list', "--project=$projectId", '--format=value(name)'
    ) -Quiet
    $clusterLines = @($clusters.Output -split "`n" | Where-Object { $_.Trim() })
    if ($clusterLines.Count -eq 0) { Write-Ok "No GKE cluster left" }
    else { Write-Warn "GKE cluster(s) still present: $($clusterLines -join ', ')"; $exitCode = 1 }

    $vms = Invoke-Native -File 'gcloud' -Arguments @(
        'compute', 'instances', 'list', "--project=$projectId", '--format=value(name)'
    ) -Quiet
    $vmLines = @($vms.Output -split "`n" | Where-Object { $_.Trim() })
    if ($vmLines.Count -eq 0) { Write-Ok "No VM left" }
    else { Write-Warn "VM(s) still present: $($vmLines -join ', ')"; $exitCode = 1 }

    # Remove the now-dead kubectl context so kubectl doesn't target a deleted cluster
    if ($clusterName -and $destroyed -and (Get-Command kubectl -ErrorAction SilentlyContinue)) {
        $ctx = "gke_${projectId}_*_${clusterName}"
        $contexts = Invoke-Native -File 'kubectl' -Arguments @('config', 'get-contexts', '-o', 'name') -Quiet
        foreach ($c in ($contexts.Output -split "`n" | Where-Object { $_ -like $ctx })) {
            Invoke-Native -File 'kubectl' -Arguments @('config', 'delete-context', $c.Trim()) -Quiet | Out-Null
            Write-Ok "kubectl context '$($c.Trim())' removed"
        }
    }

    Write-Step "Done"
    if ($destroyed -and $exitCode -eq 0) {
        Write-Ok "'$Environment' is down. Only the state bucket remains (near-zero cost)."
        Write-Info "Tomorrow: .\scripts\infra-up.ps1 -Env $Environment"
    }
}
finally {
    Remove-Item $planFile -ErrorAction SilentlyContinue
    Pop-Location
    Stop-Transcript -ErrorAction SilentlyContinue | Out-Null
}
exit $exitCode
