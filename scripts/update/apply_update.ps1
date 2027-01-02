# Puts a downloaded version of the game in place. Started by scripts/update/updater.gd, never by hand.
# Keep this file plain ASCII: Windows PowerShell 5.1 reads scripts without a byte order mark as ANSI.
#
# 1. While the game is still open: check the download, unpack or back up, and look for anything that would stop
#    the install. The answer goes to status.json; the game only closes when it says "ready".
# 2. When the game has closed: install. A setup copy runs the setup without windows, a zip copy gets its files
#    moved aside and the new ones moved in. Any error puts the old version back.
# 3. Open the game again. result.json tells it how it went, and it answers with the file "seen". A new version
#    that closes before that answer does not work here: the old one is put back and opened.
# Nothing outside the game folder and the game's own update folder is touched, and nothing asks for
# administrator rights.
param([Parameter(Mandatory)][string]$Job)
$ErrorActionPreference = 'Stop'

$j = [IO.File]::ReadAllText($Job) | ConvertFrom-Json
$dir = [IO.Path]::GetFullPath($j.dir)
$app = [IO.Path]::GetFullPath($j.app)
$exe = Join-Path $app $j.exe
$file = [IO.Path]::GetFullPath($j.file)
$version = [string]$j.version
$watch = if ($j.watch) { [int]$j.watch } else { 90 }          # seconds (the test shortens it)
$incoming = Join-Path $app '_eml_new'                         # zip copies: next to the game, so files can be moved
$aside = Join-Path $app '_eml_previous'
$backup = Join-Path $dir 'previous'                           # setup copies
$moves = New-Object System.Collections.ArrayList
$kept = 'Your version is unchanged and still works.'
Set-Location -LiteralPath $env:SystemRoot                     # never stand in a folder that has to change
[Environment]::CurrentDirectory = $env:SystemRoot

function Write-Json($name, $data) {
    $to = Join-Path $dir $name
    [IO.File]::WriteAllText("$to.part", ($data | ConvertTo-Json -Compress))
    if (Test-Path -LiteralPath $to) { Remove-Item -LiteralPath $to -Force }
    [IO.File]::Move("$to.part", $to)                          # the game never reads half a file
}
function Write-Status($phase, $text) { Write-Json 'status.json' @{ phase = $phase; text = $text } }
function Write-Result($ok, $text) {                           # a full disk must not stop the game from opening again
    try { Write-Json 'result.json' @{ ok = $ok; version = $version; text = $text } } catch { }
}

function Remove-Folder($path) {
    if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Recurse -Force -Confirm:$false -ErrorAction SilentlyContinue }
}

function Invoke-Retry($what, [scriptblock]$do) {
    foreach ($try in 1..12) {                                 # a virus scanner holds new files for a moment
        try { & $do; return } catch { $last = $_.Exception; Start-Sleep -Milliseconds 500 }
    }
    while ($last.InnerException) { $last = $last.InnerException }
    throw "$what could not be changed, probably because another program is using it ($($last.Message))"
}
function Move-Part($from, $to) {
    Invoke-Retry (Split-Path $from -Leaf) { [IO.Directory]::Move($from, $to) }   # files too
}

function Test-OtherCopy($except) {
    $name = [IO.Path]::GetFileNameWithoutExtension($exe)
    foreach ($p in Get-Process -Name $name -ErrorAction SilentlyContinue) {
        if ($p.Id -ne $except -and $p.Path -eq $exe) { return $true }
    }
    return $false
}

function Assert-Space($path, [long]$bytes) {
    try { $free = (New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($path))).AvailableFreeSpace } catch { return }
    if ($free -lt $bytes) {
        throw "There is not enough free space on drive $([IO.Path]::GetPathRoot($path)) The update needs about $([math]::Ceiling($bytes / 1MB)) MB."
    }
}

# The files of an installed copy that a setup may replace.
function Get-GameFiles {
    Get-ChildItem -LiteralPath $app -File -Force | Where-Object { $_.Extension -in '.exe', '.dll', '.pck', '.dat', '.txt', '.msg' }
}

function Restore-Old {
    if ($j.kind -eq 'zip') {
        for ($i = $moves.Count - 1; $i -ge 0; $i--) { Move-Part $moves[$i][1] $moves[$i][0] }
        $moves.Clear()
    } else {
        foreach ($f in Get-ChildItem -LiteralPath $backup -File -Force) {
            Invoke-Retry $f.Name { Copy-Item -LiteralPath $f.FullName -Destination (Join-Path $app $f.Name) -Force }
        }
    }
}

function Install-Zip {
    New-Item -ItemType Directory -Force $aside | Out-Null
    foreach ($part in Get-ChildItem -LiteralPath $incoming -Force) {
        $to = Join-Path $app $part.Name
        if (Test-Path -LiteralPath $to) {
            $old = Join-Path $aside $part.Name
            Move-Part $to $old
            [void]$moves.Add(@($to, $old))
        }
        Move-Part $part.FullName $to
        [void]$moves.Add(@($part.FullName, $to))
    }
}

# CreateProcess, not the shell: no security or administrator window can appear, it fails instead.
function Start-Plain($path, $arguments) {
    $i = New-Object Diagnostics.ProcessStartInfo $path
    $i.Arguments = $arguments
    $i.UseShellExecute = $false
    $i.WorkingDirectory = $app
    [Diagnostics.Process]::Start($i)
}

function Install-Setup {
    # A second copy of the game would be closed by the setup without a question: NOCLOSEAPPLICATIONS.
    $p = Start-Plain $file ('/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /NOCANCEL /SP- /NOCLOSEAPPLICATIONS ' +
        '/NORESTARTAPPLICATIONS "/DIR={0}" "/LOG={1}"' -f $app, (Join-Path $dir 'setup.log'))
    if (-not $p.WaitForExit(600000)) { $p.Kill(); $p.WaitForExit(); throw 'the setup took too long' }
    if ($p.ExitCode -ne 0) { throw "the setup stopped with code $($p.ExitCode)" }
    if (-not (Test-Path -LiteralPath $exe)) { throw 'the setup left no game behind' }
    $now = (Get-Item -LiteralPath $exe).VersionInfo.FileVersion
    if ($now -and $now -ne "$version.0") { throw "the setup installed version $now" }
}

# Opens the game and waits for its answer: "seen", "gone" (it closed without one) or "quiet" (open, no answer).
function Open-Game {
    Remove-Item -LiteralPath (Join-Path $dir 'seen') -Force -ErrorAction SilentlyContinue
    $p = Start-Plain $exe ''
    $until = (Get-Date).AddSeconds($watch)
    while ((Get-Date) -lt $until) {
        $over = $p.HasExited                                  # read before looking for the answer
        if (Test-Path -LiteralPath (Join-Path $dir 'seen')) { return 'seen' }
        if ($over) { return 'gone' }
        Start-Sleep -Milliseconds 250
    }
    return 'quiet'
}

# ---------------------------------------------------------------- 1. while the game is open
# Held open until the end: the game leaves the update folder alone while it exists and is locked.
try { $lock = [IO.File]::Open((Join-Path $dir 'helper.lock'), 'Create', 'Write', 'None') } catch { exit 1 }
$held = $null
try {
    Write-Status 'started' ''
    $game = Get-Process -Id $j.pid
    $null = $game.Handle                                      # this process, also if its number is used again
    if (-not (Test-Path -LiteralPath $exe)) { throw 'The game was not found in its own folder.' }
    if (Test-OtherCopy $j.pid) { throw 'Another copy of the game is open. Close it, then press UPDATE again.' }

    # Checked again here, and nobody can change the file from now on.
    $held = [IO.File]::Open($file, 'Open', 'Read', 'Read')
    $sha = [Security.Cryptography.SHA256]::Create()
    $got = -join ($sha.ComputeHash($held) | ForEach-Object { $_.ToString('x2') })
    if ($got -ne $j.sha256) { throw 'The download is damaged. Press UPDATE to download it again.' }

    Remove-Folder $incoming
    Remove-Folder $aside
    Remove-Folder $backup
    if ((Test-Path -LiteralPath $incoming) -or (Test-Path -LiteralPath $aside)) { throw 'Files of an earlier update are still in use. Restart the PC and try again.' }
    try {                                                     # may this folder be changed at all?
        New-Item -ItemType Directory $incoming | Out-Null
        [IO.File]::WriteAllText((Join-Path $incoming 'try'), '')
        [IO.File]::Delete((Join-Path $incoming 'try'))
    } catch { throw 'Windows does not let the game change its own folder. Move the game to a folder of your own, or download the new version by hand.' }

    if ($j.kind -eq 'zip') {
        Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
        try {
            $z = [IO.Compression.ZipFile]::OpenRead($file)
            try { $size = ($z.Entries | Measure-Object Length -Sum).Sum; $count = @($z.Entries | Where-Object Name).Count } finally { $z.Dispose() }
        } catch { throw 'The downloaded zip could not be opened.' }
        Assert-Space $app ([long]$size + 50MB)
        [IO.Compression.ZipFile]::ExtractToDirectory($file, $incoming)
        $m = Get-ChildItem -LiteralPath $incoming -Recurse -File -Force | Measure-Object Length -Sum
        if ($m.Count -ne $count -or [long]$m.Sum -ne [long]$size) { throw 'The new files did not all arrive.' }
        if (-not (Test-Path -LiteralPath (Join-Path $incoming $j.exe))) { throw 'The downloaded zip does not hold the game.' }
    } else {
        Remove-Folder $incoming
        $size = (Get-GameFiles | Measure-Object Length -Sum).Sum
        Assert-Space $app ([long]$size * 2 + 50MB)
        Assert-Space $dir ([long]$size * 2 + 50MB)
        New-Item -ItemType Directory $backup | Out-Null
        foreach ($f in Get-GameFiles) { Copy-Item -LiteralPath $f.FullName -Destination $backup }
        if ((Get-ChildItem -LiteralPath $backup -File -Force | Measure-Object Length -Sum).Sum -ne $size) { throw 'The old version could not be backed up.' }
    }
    Write-Status 'ready' ''
} catch {
    Remove-Folder $incoming
    Remove-Folder $backup
    if ($held) { $held.Dispose() }
    try { Write-Status 'failed' "$($_.Exception.Message)" } catch { }
    $lock.Dispose()
    exit 1
}

# ---------------------------------------------------------------- 2. when it has closed
$closed = $game.WaitForExit(180000)
if (-not $closed -or -not (Test-Path -LiteralPath (Join-Path $dir 'go'))) {
    # Still open, or it was closed by something else than the update: change nothing.
    Remove-Folder $incoming
    Remove-Folder $backup
    if ($closed) { Remove-Item -LiteralPath (Join-Path $dir 'status.json') -Force -ErrorAction SilentlyContinue }
    else { Write-Result $false "The game did not close, so nothing was installed. $kept" }
    $held.Dispose()
    $lock.Dispose()
    exit 1
}
$ok = $false
$text = ''
try {
    if (Test-OtherCopy $j.pid) { throw 'another copy of the game was open' }
    if ($j.kind -eq 'zip') { Install-Zip } else { Install-Setup }
    $ok = $true
} catch {
    $text = "Version $version was not installed: $($_.Exception.Message). $kept"
    try { Restore-Old } catch {
        $text = "Version $version was not installed, and the old version could not be put back completely ($($_.Exception.Message)). Download the game again from GitHub. Your settings and progress are safe."
    }
}
$held.Dispose()

# ---------------------------------------------------------------- 3. open it again
Write-Result $ok $text
$said = try { Open-Game } catch { 'gone' }
if ($ok -and $said -eq 'gone') {
    try {
        Restore-Old
        Write-Result $false "Version $version closed as soon as it opened on this PC, so the version you had was put back."
    } catch { Write-Result $false "Version $version does not open on this PC, and the old version could not be put back ($($_.Exception.Message)). Download the game again from GitHub. Your settings and progress are safe." }
    $said = try { Open-Game } catch { 'gone' }
}
$lock.Dispose()
if ($said -eq 'seen') {
    Remove-Folder $incoming
    Remove-Folder $aside
    if ((Split-Path $dir -Leaf) -like 'update*') { Remove-Folder $dir }     # only the folder the game made for this
}
