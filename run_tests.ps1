# Runs the gdUnit4 test suites headless.
# Uses $env:GODOT if set, otherwise the console build copied into tools/godot/.
param([string]$Tests = "res://tests")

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

# Import once so class_name scripts are registered (needed on a fresh clone).
& $godot --headless --path . --import | Out-Null

& $godot --headless --path . -s -d --remote-debug tcp://127.0.0.1:0 `
    res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a $Tests --ignoreHeadlessMode -c
$code = $LASTEXITCODE
& $godot --headless --path . --quiet -s res://addons/gdUnit4/bin/GdUnitCopyLog.gd -a $Tests | Out-Null
exit $code
