<#
.SYNOPSIS
  Tests scripts/update/apply_update.ps1 (the helper that puts an update in place) without Godot, in about 30 seconds.
.DESCRIPTION
  Small stand-in programs play the game and the setup, in a temporary folder with a space and non-English letters in
  its name. No window opens, nothing is downloaded, no installed game is touched. Keep this file plain ASCII.
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\update_swap_check.ps1
#>
$ErrorActionPreference = 'Stop'
$Helper = Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts\update\apply_update.ps1'
$Exe = 'ElementalMovementLab.exe'
$Root = Join-Path $env:TEMP ('eml update ' + [char]0xE9 + [char]0x4E2D + ' ' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$Bin = Join-Path $Root 'bin'
New-Item -ItemType Directory -Force $Bin | Out-Null
$script:failed = 0
$script:started = @()

function Check($what, $ok, $detail = '') {
    if (-not $ok) { $script:failed++ }
    Write-Host ('{0}  {1}  {2}' -f $(if ($ok) { 'PASS' } else { 'FAIL' }), $what, $(if ($ok) { '' } else { $detail }))
}

# A game that answers the helper the way updater.gd does, or (broken) closes at once. "wait" keeps it open.
function New-Game($path, $version, $broken) {
    $body = if ($broken) { 'return 3;' } else { @'
        string here = AppDomain.CurrentDomain.BaseDirectory;
        if (a.Length > 0 && a[0] == "wait") { System.Threading.Thread.Sleep(60000); return 0; }
        string dir = File.ReadAllText(Path.Combine(here, "where.cfg"));
        string r = Path.Combine(dir, "result.json");
        File.WriteAllText(Path.Combine(here, "told.cfg"), "VERSION " + File.ReadAllText(r));
        File.Delete(r);
        File.WriteAllText(Path.Combine(dir, "seen"), "");
        return 0;
'@.Replace('VERSION', $version) }
    Build $path $version "static int Main(string[] a) { $body }"
}
# A setup that installs new.bin from beside it, or breaks the game half way and stops with an error.
function New-Setup($path, $newGame, $broken) {
    $src = $newGame.Replace('\', '\\')
    $end = if ($broken) { 'File.WriteAllText(to, "half a file"); return 4;' } else { "File.Copy(@`"$newGame`", to, true); return 0;" }
    Build $path '9.9.9' ('static int Main(string[] a) { string d = ""; foreach (string s in a) if (s.StartsWith("/DIR=")) d = s.Substring(5); ' +
        "string to = Path.Combine(d, `"$Exe`"); $end }")
}
function Build($path, $version, $main) {
    $code = "using System; using System.IO; [assembly: System.Reflection.AssemblyFileVersion(`"$version.0`")] public class P { $main }"
    $out = Join-Path $env:TEMP ('eml' + [guid]::NewGuid().ToString('N') + '.exe')    # the compiler dislikes the odd letters
    Add-Type -TypeDefinition $code -OutputAssembly $out -OutputType WindowsApplication
    Move-Item -LiteralPath $out -Destination $path -Force
}
function Start-Game($app) {
    $i = New-Object Diagnostics.ProcessStartInfo (Join-Path $app $Exe)
    $i.Arguments = 'wait'; $i.UseShellExecute = $false
    $p = [Diagnostics.Process]::Start($i)
    $script:started += $p
    $p
}
function Get-Version($app) { (Get-Item -LiteralPath (Join-Path $app $Exe)).VersionInfo.FileVersion }

# One update from 1.0.0 to 2.0.0. Returns what the game would see.
function Invoke-Case($name, $kind, $payload, $options = @{}) {
    $app = Join-Path $Root "$name game"
    $dir = Join-Path $Root "$name data\update"
    New-Item -ItemType Directory -Force $app, $dir | Out-Null
    Copy-Item -LiteralPath "$Bin\v1.exe" (Join-Path $app $Exe)
    [IO.File]::WriteAllText("$app\where.cfg", $dir)
    [IO.File]::WriteAllText("$app\THIRD_PARTY_NOTICES.txt", 'old notices')
    [IO.File]::WriteAllText("$app\mine.sav", 'a file of the player')
    $file = Join-Path $dir (Split-Path $payload -Leaf)
    Copy-Item -LiteralPath $payload $file
    $hash = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLower()
    if ($options.badhash) { $hash = '0' * 64 }
    $game = Start-Game $app
    if ($options.second) { $second = Start-Game $app }
    $job = @{ pid = $game.Id; kind = $kind; file = $file; sha256 = $hash; app = $app; exe = $Exe; version = '2.0.0'; dir = $dir; watch = 8 }
    [IO.File]::WriteAllText("$dir\job.json", ($job | ConvertTo-Json))
    $i = New-Object Diagnostics.ProcessStartInfo "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    $i.Arguments = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$Helper`" -Job `"$dir\job.json`""
    $i.UseShellExecute = $false; $i.CreateNoWindow = $true
    $h = [Diagnostics.Process]::Start($i)
    $script:started += $h
    $status = $null
    foreach ($n in 1..200) {
        Start-Sleep -Milliseconds 100
        if (Test-Path -LiteralPath "$dir\status.json") {
            try { $status = [IO.File]::ReadAllText("$dir\status.json") | ConvertFrom-Json } catch { }
            if ($status.phase -in 'ready', 'failed') { break }
        }
    }
    if ($status.phase -eq 'ready') {
        if ($options.hold) { $hold = [IO.File]::Open("$app\THIRD_PARTY_NOTICES.txt", 'Open', 'Read', 'Read') }   # a file that cannot be moved
        if (-not $options.nogo) { [IO.File]::WriteAllText("$dir\go", '') }
    }
    $game.Kill()
    if (-not $h.WaitForExit(60000)) { $h.Kill(); Check "$name : helper finished" $false }
    if ($hold) { $hold.Dispose() }
    if ($second) { $second.Kill(); $second.WaitForExit() }
    @{ app = $app; dir = $dir; status = $status; version = (Get-Version $app)
       told = $(if (Test-Path -LiteralPath "$app\told.cfg") { [IO.File]::ReadAllText("$app\told.cfg") } else { '' })
       notices = [IO.File]::ReadAllText("$app\THIRD_PARTY_NOTICES.txt") }
}
function Test-Clean($name, $r) {
    Check "$name : player's file is still there" ((Get-Content -LiteralPath "$($r.app)\mine.sav") -eq 'a file of the player')
    Check "$name : nothing left over" (-not (Test-Path -LiteralPath "$($r.app)\_eml_new") -and -not (Test-Path -LiteralPath "$($r.app)\_eml_previous") -and -not (Test-Path -LiteralPath $r.dir))
}

try {
    New-Game "$Bin\v1.exe" '1.0.0' $false
    New-Game "$Bin\v2.exe" '2.0.0' $false
    New-Game "$Bin\v2bad.exe" '2.0.0' $true
    New-Setup "$Bin\setup good.exe" "$Bin\v2.exe" $false
    New-Setup "$Bin\setup bad.exe" "$Bin\v2.exe" $true
    New-Setup "$Bin\setup nostart.exe" "$Bin\v2bad.exe" $false
    foreach ($z in @('good', 'v2'), @('nostart', 'v2bad')) {
        $f = Join-Path $Bin "zip $($z[0])"
        New-Item -ItemType Directory $f | Out-Null
        Copy-Item -LiteralPath "$Bin\$($z[1]).exe" "$f\$Exe"
        [IO.File]::WriteAllText("$f\THIRD_PARTY_NOTICES.txt", 'new notices')
        Compress-Archive -Path "$f\*" -DestinationPath "$f.zip"
    }
    [IO.File]::WriteAllText("$Bin\zip broken.zip", 'this is not a zip')

    $r = Invoke-Case 'zip good' 'zip' "$Bin\zip good.zip"
    Check 'zip good : new version in place' ($r.version -eq '2.0.0.0' -and $r.notices -eq 'new notices') "$($r.version) $($r.status.text)"
    Check 'zip good : the new game was told' ($r.told -match '^2\.0\.0 .*"ok":true') $r.told
    Test-Clean 'zip good' $r

    $r = Invoke-Case 'zip swap fails' 'zip' "$Bin\zip good.zip" @{ hold = $true }
    Check 'zip swap fails : old version restored' ($r.version -eq '1.0.0.0' -and $r.notices -eq 'old notices') "$($r.version) $($r.notices)"
    Check 'zip swap fails : the old game was told why' ($r.told -match '^1\.0\.0 .*THIRD_PARTY_NOTICES') $r.told
    Test-Clean 'zip swap fails' $r

    $r = Invoke-Case 'zip does not start' 'zip' "$Bin\zip nostart.zip"
    Check 'zip does not start : old version restored' ($r.version -eq '1.0.0.0' -and $r.notices -eq 'old notices') $r.version
    Check 'zip does not start : the old game was told why' ($r.told -match '^1\.0\.0 .*closed as soon') $r.told
    Test-Clean 'zip does not start' $r

    $r = Invoke-Case 'zip broken' 'zip' "$Bin\zip broken.zip"
    Check 'zip broken : refused while the game is open' ($r.status.phase -eq 'failed' -and $r.version -eq '1.0.0.0') $r.status.phase

    $r = Invoke-Case 'bad hash' 'zip' "$Bin\zip good.zip" @{ badhash = $true }
    Check 'bad hash : refused while the game is open' ($r.status.phase -eq 'failed' -and $r.status.text -match 'damaged' -and $r.version -eq '1.0.0.0') $r.status.text

    $r = Invoke-Case 'second copy' 'zip' "$Bin\zip good.zip" @{ second = $true }
    Check 'second copy : refused' ($r.status.phase -eq 'failed' -and $r.status.text -match 'Another copy' -and $r.version -eq '1.0.0.0') $r.status.text

    $r = Invoke-Case 'closed by hand' 'zip' "$Bin\zip good.zip" @{ nogo = $true }
    Check 'closed by hand : nothing installed or opened' ($r.version -eq '1.0.0.0' -and $r.told -eq '') $r.version

    $r = Invoke-Case 'setup good' 'setup' "$Bin\setup good.exe"
    Check 'setup good : new version in place' ($r.version -eq '2.0.0.0' -and $r.told -match '^2\.0\.0 .*"ok":true') "$($r.version) $($r.status.text) $($r.told)"
    Test-Clean 'setup good' $r

    $r = Invoke-Case 'setup fails' 'setup' "$Bin\setup bad.exe"
    Check 'setup fails : old version restored' ($r.version -eq '1.0.0.0' -and $r.told -match '^1\.0\.0 .*code 4') "$($r.version) $($r.told)"
    Test-Clean 'setup fails' $r

    $r = Invoke-Case 'setup does not start' 'setup' "$Bin\setup nostart.exe"
    Check 'setup does not start : old version restored' ($r.version -eq '1.0.0.0' -and $r.told -match 'closed as soon') "$($r.version) $($r.told)"
    Test-Clean 'setup does not start' $r
}
finally {
    foreach ($p in $script:started) { if (-not $p.HasExited) { $p.Kill() } }
    Start-Sleep -Milliseconds 300
    Remove-Item -LiteralPath $Root -Recurse -Force -Confirm:$false -ErrorAction SilentlyContinue
}
if ($script:failed) { Write-Host "$($script:failed) FAILED"; exit 1 }
Write-Host 'ALL PASSED'
