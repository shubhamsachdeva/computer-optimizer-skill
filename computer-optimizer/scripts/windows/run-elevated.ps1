<#
.SYNOPSIS
  Runs optimize.ps1 / undo.ps1 / diagnose.ps1 elevated and returns the output to the caller.

.DESCRIPTION
  An AI agent's shell is normally not elevated and cannot approve UAC itself. This helper
  opens ONE UAC prompt (the user clicks Yes), runs the given script with its arguments in an
  elevated PowerShell, saves the output to a log, and prints that log here so the agent can
  read the result. If the user clicks No, it says so and changes nothing.

.EXAMPLE
  .\run-elevated.ps1 optimize.ps1 -Action restore-point,clean-update-cache -Apply
  .\run-elevated.ps1 diagnose.ps1
#>
param(
    [Parameter(Mandatory = $true, Position = 0)][ValidateSet('optimize.ps1', 'undo.ps1', 'diagnose.ps1')][string]$Script,
    [Parameter(ValueFromRemainingArguments = $true)][string[]]$Rest
)
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$target = Join-Path $here $Script
$stateDir = Join-Path $env:LOCALAPPDATA 'ComputerOptimizer'
New-Item -ItemType Directory -Force -Path $stateDir | Out-Null
$log = Join-Path $stateDir ("elevated-{0:yyyyMMdd-HHmmss}.log" -f (Get-Date))

# Re-quote remaining args so values with spaces survive the hop
$argText = ($Rest | ForEach-Object { if ($_ -match '^-') { $_ } else { "'" + ($_ -replace "'", "''") + "'" } }) -join ' '
$inner = "& '$($target -replace "'", "''")' $argText *>&1 | Out-File -FilePath '$($log -replace "'", "''")' -Encoding utf8"
$encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($inner))

Write-Output "Requesting administrator rights - please click 'Yes' on the Windows UAC prompt..."
try {
    $p = Start-Process -FilePath 'powershell.exe' -Verb RunAs -Wait -PassThru -WindowStyle Hidden `
        -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', $encoded -ErrorAction Stop
} catch {
    Write-Output "Elevation was declined or failed: $($_.Exception.Message). Nothing was changed."
    exit 1
}
if (Test-Path $log) { Get-Content $log -Encoding UTF8 } else { Write-Output "No output captured (exit code $($p.ExitCode))." }
Write-Output "--- elevated run finished (log: $log)"
