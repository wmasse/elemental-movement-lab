<#
.SYNOPSIS
  Writes the text of a GitHub release from scripts/update/whatsnew.json. Keep this file plain ASCII.
.DESCRIPTION
  The game shows players the part under "## What's new", so keep that heading. build_installer.ps1 runs this and
  leaves release-notes-X.Y.Z.md beside the setup.
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\release_notes.ps1 -Version 0.5.0 -Out notes.md
  gh release create v0.5.0 --prerelease --title "0.5.0" --notes-file notes.md <setup.exe> <zip>
#>
param([Parameter(Mandatory)][ValidatePattern('^\d+\.\d+\.\d+$')][string]$Version, [string]$Out)
$ErrorActionPreference = 'Stop'
$file = Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts\update\whatsnew.json'
$r = ([IO.File]::ReadAllText($file) | ConvertFrom-Json).releases | Where-Object version -eq $Version | Select-Object -First 1
if (-not $r) { throw "scripts/update/whatsnew.json has no entry for $Version. Add one first: players read it in the game." }
$t = @("## What's new", '')
if ($r.sub) { $t += $r.sub, '' }
foreach ($x in $r.new) { $t += "- $x" }
foreach ($part in @('changes', 'Changes'), @('fixes', 'Fixes')) {
    if (@($r.($part[0])).Count) { $t += '', "### $($part[1])"; foreach ($x in $r.($part[0])) { $t += "- $x" } }
}
$t += '', '## Install', '',
    "From 0.5.0 on the game updates itself. The first time: download ``ElementalMovementLab-Setup-$Version.exe`` below and run it, or unpack the zip and run the exe. The game is not code-signed, so Windows may warn about an unknown publisher.",
    '', 'Everyone in a game needs the same version.'
$text = ($t -join "`n") + "`n"
if ($Out) {
    $Out = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
    [IO.File]::WriteAllText($Out, $text, (New-Object Text.UTF8Encoding($false)))
} else { $text }
