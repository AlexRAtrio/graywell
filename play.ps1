# Opens the game. Uses $env:GODOT if set, otherwise the build in tools/godot/.
# Run with: powershell -ExecutionPolicy Bypass -File .\play.ps1
# Another scene: ... -File .\play.ps1 res://path/to/scene.tscn
# Phone controls with the mouse as a finger: ... -File .\play.ps1 -Touch
param([string]$Scene = "", [switch]$Touch)
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

$godot = $env:GODOT
if (-not $godot) {
    $godot = Get-ChildItem "tools/godot/Godot_v*_win64.exe" -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notlike "*_console.exe" } |
        Sort-Object Name -Descending | Select-Object -First 1 -ExpandProperty FullName
}
if (-not $godot -or -not (Test-Path $godot)) {
    Write-Error "Godot not found. Set `$env:GODOT or copy Godot into tools/godot/."
}

# Make sure imports are up to date after a branch switch, then launch.
$ErrorActionPreference = "Continue"
& $godot --headless --path . --import 2>&1 | Out-Null
$launch = @("--path", ".")
if ($Scene) { $launch += $Scene }
if ($Touch) { $launch += @("--", "--touch") }
Start-Process $godot -ArgumentList $launch
