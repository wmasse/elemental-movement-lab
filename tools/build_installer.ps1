<#
.SYNOPSIS
  Builds the Windows game, a setup.exe and a no-install zip.
.DESCRIPTION
  Needs Godot 4.8 (winget install GodotEngine.GodotEngine), the matching export templates,
  and Inno Setup 6 (winget install JRSoftware.InnoSetup).
  The project is copied to a temp folder first; nothing is imported or exported in place.
  -Version goes into the game (scripts/update/version.gd of the copy). Without it the game says "dev" and never
  updates itself. A version needs an entry in scripts/update/whatsnew.json; its text for the GitHub release is
  written beside the setup as release-notes-X.Y.Z.md.
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\build_installer.ps1
  powershell -ExecutionPolicy Bypass -File tools\build_installer.ps1 -Version 0.2.0 -OutputDir C:\out
#>
param(
    [ValidatePattern('^\d+\.\d+\.\d+$')]
    [string]$Version = '0.1.0',
    [string]$OutputDir,
    [string]$GodotExe,
    [switch]$SkipTest
)
$ErrorActionPreference = 'Stop'

$Project = Split-Path -Parent $PSScriptRoot
if (-not $OutputDir) { $OutputDir = Join-Path $Project 'build' }
$OutputDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDir)

# --- tools
if (-not $GodotExe) {
    $GodotExe = Get-ChildItem "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_*\Godot_v4.8*_console.exe" -ErrorAction SilentlyContinue |
        Where-Object Name -notmatch 'mono' | Select-Object -First 1 -ExpandProperty FullName
}
if (-not $GodotExe -or -not (Test-Path $GodotExe)) { throw 'Godot 4.8 console exe not found. Pass -GodotExe.' }

$Iscc = @("$env:LOCALAPPDATA\Programs", ${env:ProgramFiles(x86)}, $env:ProgramFiles) |
    ForEach-Object { Join-Path $_ 'Inno Setup 6\ISCC.exe' } |
    Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $Iscc) { throw 'ISCC.exe not found. Run: winget install --id JRSoftware.InnoSetup -e' }

$Template = "$env:APPDATA\Godot\export_templates\4.8.stable\windows_release_x86_64.exe"
if (-not (Test-Path $Template)) { throw "Export template missing: $Template" }

# --- copy the project
$Work = Join-Path $env:TEMP ('eml-build-' + [guid]::NewGuid().ToString('N'))
$Src = Join-Path $Work 'project'
$Game = Join-Path $Work 'game'
New-Item -ItemType Directory -Force $Src, $Game, $OutputDir | Out-Null

try {
    robocopy $Project $Src /E /XD (Join-Path $Project '.git') (Join-Path $Project '.godot') (Join-Path $Project 'build') $OutputDir /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy failed ($LASTEXITCODE)" }
    Remove-Item "$Src\tools\*_capture.gd", "$Src\tools\AGENT_BRIEF.md" -Force -ErrorAction SilentlyContinue

    # Old hero models kept in the project for reference never ship.
    Get-ChildItem "$Src\assets\characters" -Recurse -Include *_v1.glb, *_rigid_backup* -ErrorAction SilentlyContinue |
        Remove-Item -Force -ErrorAction SilentlyContinue

    # The character scripts read the .glb files themselves (GLTFDocument), so the raw files
    # must ship. "keep" stops Godot replacing them with an imported scene.
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    Get-ChildItem "$Src\assets" -Recurse -Filter *.glb | ForEach-Object {
        [IO.File]::WriteAllText($_.FullName + '.import', "[remap]`n`nimporter=`"keep`"`n", $utf8)
    }

    # The version the running game reads (scripts/update/updater.gd) and what is new in it.
    if ($PSBoundParameters.ContainsKey('Version')) {
        $vf = "$Src\scripts\update\version.gd"
        $before = [IO.File]::ReadAllText($vf)
        $after = $before.Replace('const VERSION := "dev"', "const VERSION := `"$Version`"")
        if ($after -eq $before) { throw 'scripts/update/version.gd has no line: const VERSION := "dev"' }
        [IO.File]::WriteAllText($vf, $after, $utf8)
        & "$PSScriptRoot\release_notes.ps1" -Version $Version -Out (Join-Path $OutputDir "release-notes-$Version.md")
    }

    $preset = "$Src\export_presets.cfg"
    $text = [IO.File]::ReadAllText($preset) -replace '(application/(file|product)_version=)"[^"]*"', "`$1`"$Version.0`""
    [IO.File]::WriteAllText($preset, $text, $utf8)

    # --- export
    $Exe = Join-Path $Game 'ElementalMovementLab.exe'
    & $GodotExe --headless --path $Src --import
    if ($LASTEXITCODE -ne 0) { throw "Godot import failed ($LASTEXITCODE)" }
    & $GodotExe --headless --path $Src --export-release 'Windows Desktop' $Exe
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $Exe)) { throw "Godot export failed ($LASTEXITCODE)" }
    Copy-Item "$PSScriptRoot\THIRD_PARTY_NOTICES.txt" $Game

    # --- smoke test the exported game
    if (-not $SkipTest) {
        $log = Join-Path $OutputDir 'selftest.log'
        $errLog = Join-Path $OutputDir 'selftest.err.log'
        # Captured from stdout: --log-file loses buffered lines if the game crashes.
        $p = Start-Process $Exe -ArgumentList '--headless -- --selftest' -WorkingDirectory $Game -PassThru `
            -RedirectStandardOutput $log -RedirectStandardError $errLog
        $null = $p.Handle  # without this, PowerShell 5.1 loses the exit code
        if (-not $p.WaitForExit(240000)) { $p.Kill(); throw "Self test timed out. See $log" }
        $out = [IO.File]::ReadAllText($log) + [IO.File]::ReadAllText($errLog)
        if ($out -notmatch 'SELFTEST DONE') { throw "Self test did not finish. See $log" }
        $bad = $out -split "`n" | Where-Object { $_ -match 'SCRIPT ERROR|Parse Error|SHADER ERROR|could not load|Failed to load|Cannot open file' }
        if ($bad) { throw "Self test found errors (see $log):`n$($bad -join "`n")" }
        if ($p.ExitCode -ne 0) { Write-Warning "Self test finished, but the game exited with code $($p.ExitCode)." }
        else { Write-Host 'Self test passed.' }
    }

    # --- package
    $Zip = Join-Path $OutputDir "ElementalMovementLab-$Version-windows-x64.zip"
    Remove-Item $Zip -Force -ErrorAction SilentlyContinue
    Compress-Archive -Path "$Game\*" -DestinationPath $Zip -CompressionLevel Optimal

    & $Iscc /Qp "/DAppVersion=$Version" "/DSourceDir=$Game" "/DOutputDir=$OutputDir" "$PSScriptRoot\installer.iss"
    if ($LASTEXITCODE -ne 0) { throw "ISCC failed ($LASTEXITCODE)" }

    Copy-Item $Exe $OutputDir -Force
    # Keeps the Godot editor from scanning the output folder when it is inside the project.
    New-Item -ItemType File (Join-Path $OutputDir '.gdignore') -Force | Out-Null

    $Setup = Join-Path $OutputDir "ElementalMovementLab-Setup-$Version.exe"
    Get-Item $Setup, $Zip | ForEach-Object {
        '{0}  {1} bytes  SHA256 {2}' -f $_.FullName, $_.Length, (Get-FileHash $_.FullName -Algorithm SHA256).Hash
    }
}
finally {
    Remove-Item $Work -Recurse -Force -ErrorAction SilentlyContinue
}
