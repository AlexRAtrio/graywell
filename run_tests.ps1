# Runs the gdUnit4 test suites headless and prints a short summary.
# Uses $env:GODOT if set, otherwise the console build copied into tools/godot/.
#   -Full   show the whole gdUnit log instead of the summary
# The full log of the last run is always saved to reports/last_run.log.
param([string]$Tests = "res://tests", [switch]$Full)

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

$godot = $env:GODOT
if (-not $godot) {
    $godot = Get-ChildItem "tools/godot/Godot_v*_console.exe" -ErrorAction SilentlyContinue |
        Sort-Object Name -Descending | Select-Object -First 1 -ExpandProperty FullName
}
if (-not $godot -or -not (Test-Path $godot)) {
    Write-Error "Godot not found. Set `$env:GODOT or copy the console build into tools/godot/."
}

# Native stderr would otherwise become terminating errors under "Stop".
$ErrorActionPreference = "Continue"

# Import once so class_name scripts are registered (needed on a fresh clone).
& $godot --headless --path . --import 2>&1 | Out-Null

# --remote-debug tcp://127.0.0.1:0 keeps Godot's interactive debugger from
# blocking on errors. It makes Godot print a harmless "unable to connect"
# error, which is filtered out below.
$noise = 'remote port number must be|Remote Debugger: Unable to connect|at: connect_to_host|at: create_tcp'
$ansi = "$([char]27)\[[0-9;]*[A-Za-z]"
$log = & $godot --headless --path . -s -d --remote-debug tcp://127.0.0.1:0 `
    res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a $Tests --ignoreHeadlessMode -c 2>&1 |
    ForEach-Object { ($_.ToString() -replace $ansi, '') } |
    Where-Object { $_ -notmatch $noise }
$code = $LASTEXITCODE
& $godot --headless --path . --quiet -s res://addons/gdUnit4/bin/GdUnitCopyLog.gd -a $Tests 2>&1 | Out-Null

New-Item -ItemType Directory -Force reports | Out-Null
$log | Set-Content -Encoding utf8 reports/last_run.log

if ($Full) {
    $log
} else {
    # Each failing test with its report (up to the next blank line), then the totals.
    $inFailure = $false
    foreach ($line in $log) {
        if ($line -match '^\s*(Statistics|Overall Summary):') { $inFailure = $false; continue }
        if ($line -cmatch ' (FAILED|ERROR)\b' -or $line -match '^\s*(SCRIPT ERROR|Parse Error)') { $inFailure = $true }
        elseif ($line.Trim() -eq '') { if ($inFailure) { "" }; $inFailure = $false }
        if ($inFailure -and $line -notmatch '^\s*Report:$') { $line }
    }
    $log | Where-Object { $_ -match '^Overall Summary:' } | ForEach-Object { $_.Trim() }
}

if ($code -eq 0) {
    Write-Host "TESTS PASSED" -ForegroundColor Green
} else {
    Write-Host "TESTS FAILED (exit $code). Full log: reports/last_run.log" -ForegroundColor Red
}
exit $code
