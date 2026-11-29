<#
.SYNOPSIS
  Reverses changes recorded by optimize.ps1 (newest first). PREVIEW BY DEFAULT.

.EXAMPLE
  .\undo.ps1 -List                 # show the change ledger
  .\undo.ps1 -Id 1a2b3c4d          # preview undoing one change
  .\undo.ps1 -Id 1a2b3c4d -Apply   # undo it
  .\undo.ps1 -Last 3 -Apply        # undo the three most recent reversible changes
  .\undo.ps1 -All -Apply           # undo everything still active
#>
[CmdletBinding()]
param([switch]$List, [string[]]$Id, [int]$Last, [switch]$All, [switch]$Apply)

$ErrorActionPreference = 'Stop'
if ($Id) { $Id = @($Id | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
$ledger = Join-Path $env:LOCALAPPDATA 'ComputerOptimizer\ledger.jsonl'
if (-not (Test-Path $ledger)) { "No ledger found at $ledger - nothing has been changed by optimize.ps1."; return }
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

$entries = @(Get-Content $ledger -Encoding UTF8 | Where-Object { $_.Trim() } | ForEach-Object { $_ | ConvertFrom-Json })
$undone = @{}
foreach ($e in $entries) { if ($e.action -eq 'undo') { $undone[$e.undo_of] = $true } }
$active = @($entries | Where-Object { $_.action -ne 'undo' -and -not $undone.ContainsKey($_.id) })

if ($List -or (-not $Id -and -not $Last -and -not $All)) {
    "Change ledger ($ledger):"
    foreach ($e in $entries | Where-Object { $_.action -ne 'undo' }) {
        $state = if ($undone.ContainsKey($e.id)) { 'undone' } elseif (-not $e.reversible) { 'permanent' } else { 'active' }
        "  {0}  {1}  {2,-20} {3,-9} {4}" -f $e.id, $e.time, $e.action, $state, $e.description
    }
    "`nUse -Id <id>, -Last N or -All (add -Apply to actually undo)."
    return
}

$todo = @()
if ($Id) { $todo = @($active | Where-Object { $Id -contains $_.id }) }
elseif ($All) { $todo = $active }
elseif ($Last) { $todo = @($active | Where-Object { $_.reversible } | Select-Object -Last $Last) }
[array]::Reverse($todo)

$mode = if ($Apply) { 'APPLY' } else { 'PREVIEW' }
$reboot = $false
foreach ($e in $todo) {
    $u = $e.undo
    if (-not $e.reversible) {
        $hint = if ($u.hint) { " Hint: $($u.hint)" } else { '' }
        "[{0}] {1} ({2}) cannot be undone automatically.{3}" -f $mode, $e.id, $e.description, $hint
        continue
    }
    try {
        switch ($u.type) {
            'reg' {
                $b = $u.before
                $needAdmin = $u.path -like 'HKLM:*'
                if ($needAdmin -and -not $isAdmin) { "[SKIPPED] $($e.id) needs admin ($($u.path))"; continue }
                if ($b.existed) {
                    $data = $b.value
                    if ($b.kind -eq 'Binary') { $data = [Convert]::FromBase64String($b.value) }
                    "[{0}] {1}: restore {2}\{3} = {4}" -f $mode, $e.id, $u.path, $u.name, $(if ($b.kind -eq 'Binary') { '(binary)' } else { $b.value })
                    if ($Apply) {
                        if (-not (Test-Path -LiteralPath $u.path)) { New-Item -Path $u.path -Force | Out-Null }
                        New-ItemProperty -LiteralPath $u.path -Name $u.name -Value $data -PropertyType $b.kind -Force | Out-Null
                    }
                } else {
                    "[{0}] {1}: remove {2}\{3} (it did not exist before)" -f $mode, $e.id, $u.path, $u.name
                    if ($Apply) {
                        Remove-ItemProperty -LiteralPath $u.path -Name $u.name -ErrorAction SilentlyContinue
                        if (-not $b.keyExisted) {
                            $k = Get-Item -LiteralPath $u.path -ErrorAction SilentlyContinue
                            if ($k -and $k.ValueCount -eq 0 -and $k.SubKeyCount -eq 0) { Remove-Item -LiteralPath $u.path -ErrorAction SilentlyContinue }
                        }
                    }
                }
                if ($e.reboot) { $reboot = $true }
            }
            'cmd' {
                if (-not $isAdmin -and $u.command -match '^(powercfg /h|bcdedit|fsutil|netsh|Remove-MpPreference)') { "[SKIPPED] $($e.id) needs admin: $($u.command)"; continue }
                "[{0}] {1}: {2}" -f $mode, $e.id, $u.command
                if ($Apply) { Invoke-Expression $u.command | Out-Null }
                if ($e.reboot) { $reboot = $true }
            }
            'service' {
                if (-not $isAdmin) { "[SKIPPED] $($e.id) needs admin"; continue }
                "[{0}] {1}: service {2} StartType -> {3}" -f $mode, $e.id, $u.name, $u.startType
                if ($Apply) { Set-Service -Name $u.name -StartupType $u.startType }
            }
            'pagefile' {
                if (-not $isAdmin) { "[SKIPPED] $($e.id) needs admin"; continue }
                "[{0}] {1}: AutomaticManagedPagefile -> {2} and restore previous page file sizes" -f $mode, $e.id, $u.automatic
                if ($Apply) {
                    Get-CimInstance Win32_ComputerSystem | Set-CimInstance -Property @{ AutomaticManagedPagefile = [bool]$u.automatic }
                    foreach ($s in $u.settings) {
                        $existing = Get-CimInstance Win32_PageFileSetting | Where-Object Name -eq $s.name
                        if ($existing) { $existing | Set-CimInstance -Property @{ InitialSize = [uint32]$s.initial; MaximumSize = [uint32]$s.maximum } }
                        else { New-CimInstance -ClassName Win32_PageFileSetting -Property @{ Name = $s.name; InitialSize = [uint32]$s.initial; MaximumSize = [uint32]$s.maximum } | Out-Null }
                    }
                }
                $reboot = $true
            }
            'file' {
                if ($u.backup -and (Test-Path $u.backup)) {
                    "[{0}] {1}: restore {2} from {3}" -f $mode, $e.id, $u.path, $u.backup
                    if ($Apply) { Copy-Item -LiteralPath $u.backup -Destination $u.path -Force }
                } else {
                    "[{0}] {1}: delete {2} (did not exist before)" -f $mode, $e.id, $u.path
                    if ($Apply) { Remove-Item -LiteralPath $u.path -Force -ErrorAction SilentlyContinue }
                }
            }
            default { "[SKIPPED] $($e.id): unknown undo type '$($u.type)'"; continue }
        }
        if ($Apply) {
            ([ordered]@{ id = [guid]::NewGuid().ToString('N').Substring(0, 8); time = (Get-Date).ToString('s'); action = 'undo'; undo_of = $e.id } | ConvertTo-Json -Compress) | Add-Content -LiteralPath $ledger -Encoding UTF8
        }
    } catch { "  ERROR undoing $($e.id): $($_.Exception.Message)" }
}
if ($todo.Count -eq 0) { "Nothing to undo for that selection." }
if ($reboot) { "A RESTART is needed for some undone changes to take effect." }
if (-not $Apply -and $todo.Count) { "Preview only. Add -Apply to undo." }
