# Builds the Windows and macOS downloads into build/ on this machine.
# Needs Godot's export templates for the same version, installed once via
# the editor (Editor > Manage Export Templates) or unpacked into
# %APPDATA%\Godot\export_templates\4.7.2.stable\. The same builds are made
# on GitHub by .github/workflows/release.yml without any of this.
# Run with: powershell -ExecutionPolicy Bypass -File .\tools\release\export.ps1
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..\..")
$godot = Get-ChildItem "tools/godot/Godot_v*_win64_console.exe" | Select-Object -First 1 -ExpandProperty FullName
$ver = ([regex]'Godot_v([\d.]+)-stable').Match($godot).Groups[1].Value
$templates = Join-Path $env:APPDATA "Godot\export_templates\$ver.stable"
if (-not (Test-Path (Join-Path $templates "windows_release_x86_64.exe"))) {
    Write-Error "No export templates for Godot $ver in $templates. Install them from the editor (Editor > Manage Export Templates), or use the GitHub build."
}
New-Item -ItemType Directory -Force build/windows, build/macos | Out-Null
$ErrorActionPreference = "Continue"
& $godot --headless --path . --import 2>&1 | Out-Null
& $godot --headless --path . --export-release "Windows" build/windows/Graywell.exe
& $godot --headless --path . --export-release "macOS" build/macos/Graywell.zip
Get-ChildItem build/windows, build/macos
