# Shared helpers for infra-up.ps1 and infra-down.ps1.
# Dot-sourced, not meant to be run directly.
# NOTE: keep this file ASCII-only (Windows PowerShell 5.1 reads BOM-less files as ANSI).

Set-StrictMode -Version Latest

# ---------------------------------------------------------------------------
# Console output
# ---------------------------------------------------------------------------
function Write-Step([string]$Message) { Write-Host "`n==> $Message" -ForegroundColor Cyan }
function Write-Ok([string]$Message)   { Write-Host "    [OK]   $Message" -ForegroundColor Green }
function Write-Info([string]$Message) { Write-Host "    [INFO] $Message" -ForegroundColor Gray }
function Write-Warn([string]$Message) { Write-Host "    [WARN] $Message" -ForegroundColor Yellow }
function Write-Fail([string]$Message) { Write-Host "    [FAIL] $Message" -ForegroundColor Red }

# ---------------------------------------------------------------------------
# Paths and environment
# ---------------------------------------------------------------------------
function Get-RepoRoot { return (Resolve-Path (Join-Path $PSScriptRoot '..')).Path }

function Get-StackDir([string]$Stack = 'foundation') {
    return (Join-Path (Get-RepoRoot) "infra\$Stack")
}

# Reads `key = "value"` from a .tfvars file (simple string values only)
function Get-TfvarsValue([string]$TfvarsPath, [string]$Key) {
    $line = Select-String -Path $TfvarsPath -Pattern "^\s*$Key\s*=\s*`"([^`"]+)`"" | Select-Object -First 1
    if (-not $line) { throw "Key '$Key' not found in $TfvarsPath" }
    return $line.Matches[0].Groups[1].Value
}

# ---------------------------------------------------------------------------
# Native command runner
# Streams output to the console AND returns it, so we can classify errors.
# ---------------------------------------------------------------------------
function Invoke-Native {
    param(
        [Parameter(Mandatory)][string]$File,
        [string[]]$Arguments = @(),
        [switch]$Quiet
    )
    # Native tools write progress to stderr; don't let PowerShell turn that into exceptions
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $lines = & $File @Arguments 2>&1 | ForEach-Object {
            $text = "$_"
            if (-not $Quiet) { Write-Host $text }
            $text
        }
        $code = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $previous
    }
    return [pscustomobject]@{
        ExitCode = $code
        Output   = (@($lines) -join "`n")
    }
}

# ---------------------------------------------------------------------------
# Preflight checks
# ---------------------------------------------------------------------------
function Assert-Tools([string[]]$Tools) {
    foreach ($tool in $Tools) {
        if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
            Write-Fail "'$tool' not found in PATH. Install it, then restart your terminal/IDE."
            exit 1
        }
    }
    Write-Ok "Tools found: $($Tools -join ', ')"
}

function Assert-GcloudAuth {
    $adc = Invoke-Native -File 'gcloud' -Arguments @('auth', 'application-default', 'print-access-token') -Quiet
    if ($adc.ExitCode -ne 0) {
        Write-Fail "No Application Default Credentials (used by Terraform)."
        Write-Info "Run: gcloud auth application-default login"
        exit 1
    }
    Write-Ok "Application Default Credentials are valid"
}

# Align gcloud with the target environment (configuration if it exists, else project)
function Set-GcloudTarget([string]$Environment, [string]$ProjectId) {
    $configs = Invoke-Native -File 'gcloud' -Arguments @('config', 'configurations', 'list', '--format=value(name)') -Quiet
    if (($configs.Output -split "`n") -contains $Environment) {
        Invoke-Native -File 'gcloud' -Arguments @('config', 'configurations', 'activate', $Environment) -Quiet | Out-Null
        Write-Ok "gcloud configuration '$Environment' activated"
    }
    Invoke-Native -File 'gcloud' -Arguments @('config', 'set', 'project', $ProjectId) -Quiet | Out-Null

    # Quota/billing project used by ADC must match, or API calls may hit the wrong project
    $quota = Invoke-Native -File 'gcloud' -Arguments @('auth', 'application-default', 'set-quota-project', $ProjectId) -Quiet
    if ($quota.ExitCode -ne 0) { Write-Warn "Could not set ADC quota project (non-blocking)." }

    Write-Ok "gcloud targets project '$ProjectId'"
}

# ---------------------------------------------------------------------------
# Terraform helpers
# ---------------------------------------------------------------------------

# Classifies a Terraform failure to decide: retry, wait-and-retry, ask, or stop.
function Get-TfErrorKind([string]$Text) {
    if ($Text -match 'TERRAFORM CRASH|panic:')                     { return 'Crash' }
    if ($Text -match 'Error acquiring the state lock')             { return 'Lock' }
    if ($Text -match 'resourceInUseByAnotherResource|is already being used by|resource is in use|currently in use') {
        return 'InUse'
    }
    if ($Text -match 'Error 429|Error 5\d\d|rateLimitExceeded|RESOURCE_EXHAUSTED|UNAVAILABLE|DEADLINE_EXCEEDED|timeout|timed out|connection reset|TLS handshake|EOF|already has an operation|operation .* in progress|Please wait and try again|try again later') {
        return 'Transient'
    }
    return 'Fatal'
}

# Extracts lock ID and owner from a "state lock" error
function Get-TfLockInfo([string]$Text) {
    $id  = if ($Text -match 'ID:\s+(\S+)')    { $Matches[1] } else { $null }
    $who = if ($Text -match 'Who:\s+(.+)')    { $Matches[1].Trim() } else { 'unknown' }
    $op  = if ($Text -match 'Operation:\s+(\S+)') { $Matches[1] } else { 'unknown' }
    return [pscustomobject]@{ Id = $id; Who = $who; Operation = $op }
}

# Handles a stale lock: only offers force-unlock if the lock is ours, and always asks.
# Returns $true if the lock was released (caller may retry).
function Resolve-TfLock([string]$Text, [switch]$NonInteractive) {
    $lock = Get-TfLockInfo $Text
    Write-Warn "State is locked. ID=$($lock.Id)  Who=$($lock.Who)  Operation=$($lock.Operation)"

    $isMine = $lock.Who -match [regex]::Escape($env:COMPUTERNAME)
    if (-not $isMine) {
        Write-Fail "The lock belongs to someone else (teammate or CI). Do NOT force-unlock: wait or ask them."
        return $false
    }
    if ($NonInteractive -or -not $lock.Id) {
        Write-Info "Lock is yours (probably a crashed/interrupted run). To release it: terraform force-unlock $($lock.Id)"
        return $false
    }
    $answer = Read-Host "    The lock is yours (likely a crashed run). Release it now? (yes/no)"
    if ($answer -ne 'yes') { return $false }

    $unlock = Invoke-Native -File 'terraform' -Arguments @('force-unlock', '-force', $lock.Id)
    if ($unlock.ExitCode -eq 0) { Write-Ok "Lock released"; return $true }
    Write-Fail "force-unlock failed"
    return $false
}

# Recovers from a provider crash: kill leftover provider processes and reinstall providers
function Repair-TfProviders([string]$Environment) {
    Write-Warn "Terraform crashed. Killing leftover provider processes and reinstalling providers."
    Get-Process 'terraform-provider-*' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force '.terraform\providers' -ErrorAction SilentlyContinue
    $init = Invoke-Native -File 'terraform' -Arguments @('init', '-input=false', '-no-color', "-backend-config=backends/$Environment.hcl")
    return ($init.ExitCode -eq 0)
}

# terraform init bound to the right backend, with retries on transient errors
function Initialize-Tf([string]$Environment, [int]$MaxRetries) {
    for ($attempt = 1; $attempt -le $MaxRetries; $attempt++) {
        Write-Step "terraform init (backend: $Environment) - attempt $attempt/$MaxRetries"
        $init = Invoke-Native -File 'terraform' -Arguments @(
            'init', '-input=false', '-no-color', '-reconfigure', "-backend-config=backends/$Environment.hcl"
        )
        if ($init.ExitCode -eq 0) { Write-Ok "Backend '$Environment' initialized"; return }

        $kind = Get-TfErrorKind $init.Output
        if ($kind -eq 'Transient' -and $attempt -lt $MaxRetries) {
            Write-Warn "Transient error, retrying in 15s..."
            Start-Sleep -Seconds 15
            continue
        }
        Write-Fail "terraform init failed ($kind)."
        exit 1
    }
}

# Reads a saved plan and counts actions. Replacements/deletions are what we guard against.
function Get-TfPlanSummary([string]$PlanFile) {
    $show = Invoke-Native -File 'terraform' -Arguments @('show', '-json', '-no-color', $PlanFile) -Quiet
    if ($show.ExitCode -ne 0) { throw "terraform show failed" }
    $plan = $show.Output | ConvertFrom-Json

    $changes = @()
    if ($plan.PSObject.Properties['resource_changes'] -and $plan.resource_changes) {
        $changes = @($plan.resource_changes)
    }

    $summary = [pscustomobject]@{
        Create   = @(); Update = @(); Delete = @(); Replace = @()
    }
    foreach ($rc in $changes) {
        $actions = @($rc.change.actions)
        if ($actions -contains 'delete' -and $actions -contains 'create') { $summary.Replace += $rc.address }
        elseif ($actions -contains 'delete') { $summary.Delete += $rc.address }
        elseif ($actions -contains 'create') { $summary.Create += $rc.address }
        elseif ($actions -contains 'update') { $summary.Update += $rc.address }
    }
    return $summary
}

function Show-TfPlanSummary($Summary) {
    Write-Info ("Plan: {0} to create, {1} to update, {2} to replace, {3} to delete" -f `
        $Summary.Create.Count, $Summary.Update.Count, $Summary.Replace.Count, $Summary.Delete.Count)
    foreach ($a in $Summary.Replace) { Write-Warn "REPLACE (destroy + create): $a" }
    foreach ($a in $Summary.Delete)  { Write-Warn "DELETE: $a" }
}

# Returns a terraform output value, or $null if it does not exist (e.g. empty state)
function Get-TfOutput([string]$Name) {
    $out = Invoke-Native -File 'terraform' -Arguments @('output', '-raw', '-no-color', $Name) -Quiet
    if ($out.ExitCode -ne 0) { return $null }
    $value = $out.Output.Trim()
    if (-not $value) { return $null }
    return $value
}

function Confirm-Action([string]$Question, [switch]$AutoApprove) {
    if ($AutoApprove) { return $true }
    $answer = Read-Host "    $Question (yes/no)"
    return ($answer -eq 'yes')
}

function Start-InfraLog([string]$Name) {
    $logDir = Join-Path (Get-RepoRoot) 'logs'   # logs/ is gitignored
    New-Item -ItemType Directory -Force -Path $logDir | Out-Null
    $path = Join-Path $logDir ("{0}-{1}.log" -f $Name, (Get-Date -Format 'yyyyMMdd-HHmmss'))
    Start-Transcript -Path $path -ErrorAction SilentlyContinue | Out-Null
    Write-Info "Full log: $path"
}
