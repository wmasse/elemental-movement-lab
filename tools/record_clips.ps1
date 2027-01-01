# Renders the gameplay showcase clips (one per element plus a montage) with Godot's Movie Maker
# and encodes them with ffmpeg. One command re-renders everything from the current game:
#
#   powershell -ExecutionPolicy Bypass -File tools\record_clips.ps1 -OutDir C:\some\folder
#
# Needs: Godot 4.x (pass -Godot <exe>, or set the GODOT environment variable, or have "godot" on
# PATH) and ffmpeg / ffprobe on PATH.
#
# How it works: the choreographies in tools/clips/clip_<element>.gd drive the real player with
# real inputs. Movie Maker always records at the project's viewport size, so the script builds a
# throwaway copy of the project inside <OutDir>\_render_project whose project.godot asks for the
# wanted resolution (the real project.godot is never touched), records each clip there as MJPEG
# AVI, then cuts out the takes (frame ranges from the clip's sidecar JSON) and encodes H.264
# under the size limit with two passes. The montage is cut from the highlights marked in the
# choreographies (see $MontagePlan below).
param(
    [string]$OutDir = (Join-Path $PSScriptRoot "..\build\clips"),
    [string]$Godot = $env:GODOT,
    [string[]]$Elements = @("earth", "ice", "air", "fire", "water"),
    [int]$Width = 1920,
    [int]$Height = 1080,
    [double]$MaxMB = 9.0,
    [int]$MontageHeight = 720,       # the montage is long, so it gets fewer pixels to stay sharp under the size limit
    [switch]$SkipRender,             # only re-encode from the AVIs already in <OutDir>\raw
    [switch]$KeepRaw
)

$ErrorActionPreference = "Stop"
$Project = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
if (-not $Godot) {
    $cmd = Get-Command godot -ErrorAction SilentlyContinue
    if ($cmd) { $Godot = $cmd.Source }
}
if (-not $Godot -or -not (Test-Path $Godot)) { throw "Godot not found: pass -Godot <path to the Godot 4 console exe> or set GODOT." }
foreach ($tool in @("ffmpeg", "ffprobe")) {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) { throw "$tool is not on PATH." }
}

New-Item -ItemType Directory -Force $OutDir | Out-Null
$OutDir = (Resolve-Path $OutDir).Path
$Raw = Join-Path $OutDir "raw"
New-Item -ItemType Directory -Force $Raw | Out-Null

# Montage: highlight name, seconds to skip at its start, longest length in seconds.
$MontagePlan = @(
    @("fire_rocket_jump", 0.0, 3.6),
    @("earth_chain", 0.0, 4.6),
    @("water_dune", 0.0, 4.4),
    @("air_glide", 0.0, 4.8),
    @("ice_chute", 0.6, 4.4),
    @("earth_stair", 3.0, 3.2),
    @("water_swing_chain", 0.3, 4.0),
    @("fire_dive", 1.4, 2.2),
    @("air_stairs", 1.0, 3.6),
    @("ice_gate", 0.0, 2.6),
    @("water_geyser_zip", 0.6, 3.2),
    @("fire_dune", 0.0, 4.4)
)

function Invoke-Native([string]$exe, [string[]]$arguments, [string]$logFile) {
    # Start-Process keeps stderr chatter from being treated as a PowerShell error.
    $p = Start-Process -FilePath $exe -ArgumentList $arguments -NoNewWindow -Wait -PassThru `
        -RedirectStandardOutput $logFile -RedirectStandardError ($logFile + ".err")
    return $p.ExitCode
}

function Quote([string]$s) { return '"' + $s + '"' }

# ---------------------------------------------------------------- throwaway render project
function Build-RenderProject {
    $shadow = Join-Path $OutDir "_render_project"
    New-Item -ItemType Directory -Force $shadow | Out-Null
    foreach ($dir in @("scripts", "assets", "tools\clips")) {
        $src = Join-Path $Project $dir
        if (Test-Path $src) {
            & robocopy $src (Join-Path $shadow $dir) /MIR /NFL /NDL /NJH /NJS /NP | Out-Null
        }
    }
    Copy-Item (Join-Path $Project "main.tscn") $shadow -Force
    $lines = Get-Content (Join-Path $Project "project.godot")
    $out = New-Object System.Collections.Generic.List[string]
    $hasDisplay = $false
    foreach ($l in $lines) {
        if ($l -match '^window/size/' -or $l -match '^window/stretch/') { continue }
        $out.Add($l)
        if ($l.Trim() -eq "[display]") {
            $hasDisplay = $true
            $out.Add("window/size/viewport_width=$Width")
            $out.Add("window/size/viewport_height=$Height")
            $out.Add("window/size/mode=0")
            $out.Add("window/size/window_width_override=1280")
            $out.Add("window/size/window_height_override=720")
            $out.Add('window/stretch/mode="viewport"')
        }
    }
    if (-not $hasDisplay) {
        $out.Add(""); $out.Add("[display]")
        $out.Add("window/size/viewport_width=$Width"); $out.Add("window/size/viewport_height=$Height")
        $out.Add("window/size/mode=0"); $out.Add('window/stretch/mode="viewport"')
    }
    $out.Add(""); $out.Add("[editor]"); $out.Add("movie_writer/video_quality=0.92"); $out.Add("movie_writer/mjpeg_quality=0.92")
    [System.IO.File]::WriteAllLines((Join-Path $shadow "project.godot"), $out)
    return $shadow
}

# ---------------------------------------------------------------- record
function Record-Clip([string]$el, [string]$shadow) {
    $avi = Join-Path $Raw "$el.avi"
    $meta = Join-Path $Raw "$el.json"
    for ($try = 1; $try -le 3; $try++) {
        Remove-Item $avi, $meta -ErrorAction SilentlyContinue
        Write-Host "[$el] recording (attempt $try)..."
        $a = @("--path", (Quote $shadow), "--write-movie", (Quote $avi), "--fixed-fps", "60", "--disable-vsync",
            "--", "--run=res://tools/clips/clip_$el.gd", "--nomode", ("--clip-meta=" + (Quote $meta)))
        $p = Start-Process -FilePath $Godot -ArgumentList $a -NoNewWindow -PassThru `
            -RedirectStandardOutput (Join-Path $Raw "$el.log") -RedirectStandardError (Join-Path $Raw "$el.log.err")
        if (-not $p.WaitForExit(600000)) { $p.Kill(); Write-Host "[$el] timed out" }
        if ((Test-Path $meta) -and (Test-Path $avi)) {
            $m = Get-Content $meta -Raw | ConvertFrom-Json
            if ($m.failed -eq "" -and $m.takes.Count -gt 0) { return $true }
            Write-Host "[$el] choreography reported: $($m.failed)"
            if ($try -eq 3 -and $m.takes.Count -gt 0) { return $true }   # keep the last take rather than nothing
        } else {
            Write-Host "[$el] no result (the game may be mid-edit by someone); waiting a minute"
            if ($try -lt 3) { Start-Sleep -Seconds 60; $shadow = Build-RenderProject }
        }
    }
    return $false
}

# ---------------------------------------------------------------- encode
function Encode([string[]]$inputs, [string]$filter, [double]$seconds, [string]$dest, [int]$scaleHeight) {
    $kbps = [int][Math]::Floor($MaxMB * 8.0 * 1024.0 * 0.95 / $seconds)
    if ($kbps -gt 14000) { $kbps = 14000 }
    $vf = $filter
    if ($scaleHeight -gt 0 -and $scaleHeight -ne $Height) { $vf += ";[cut]scale=-2:${scaleHeight}:flags=lanczos[v]" } else { $vf += ";[cut]null[v]" }
    $in = @()
    foreach ($i in $inputs) { $in += @("-i", (Quote $i)) }
    $common = @("-filter_complex", (Quote $vf), "-map", "[v]", "-an", "-r", "60", "-c:v", "libx264", "-preset", "slow",
        "-b:v", "${kbps}k", "-maxrate", "$([int]($kbps * 1.6))k", "-bufsize", "$([int]($kbps * 3))k", "-pix_fmt", "yuv420p",
        "-passlogfile", (Quote (Join-Path $Raw "x264pass")))
    $log = Join-Path $Raw "ffmpeg.log"
    $c1 = Invoke-Native "ffmpeg" (@("-y", "-v", "error") + $in + $common + @("-pass", "1", "-f", "null", "NUL")) $log
    $c2 = Invoke-Native "ffmpeg" (@("-y", "-v", "error") + $in + $common + @("-pass", "2", "-movflags", "+faststart", (Quote $dest))) $log
    if ($c1 -ne 0 -or $c2 -ne 0 -or -not (Test-Path $dest)) { Write-Host "ffmpeg failed for $dest (see $log.err)"; return }
    $mb = (Get-Item $dest).Length / 1MB
    Write-Host ("  -> {0}  {1:N1} s  {2:N2} MB  ({3} kbit/s)" -f $dest, $seconds, $mb, $kbps)
}

function Encode-Clip([string]$el) {
    $avi = Join-Path $Raw "$el.avi"
    $meta = Join-Path $Raw "$el.json"
    if (-not (Test-Path $avi) -or -not (Test-Path $meta)) { Write-Host "[$el] nothing to encode"; return }
    $m = Get-Content $meta -Raw | ConvertFrom-Json
    $parts = @(); $frames = 0
    foreach ($t in $m.takes) { $parts += "between(n\,$($t[0])\,$($t[1] - 1))"; $frames += ($t[1] - $t[0]) }
    $filter = "[0:v]select='" + ($parts -join "+") + "',setpts=N/60/TB[cut]"
    Encode @($avi) $filter ($frames / 60.0) (Join-Path $OutDir "$el.mp4") 0
}

function Encode-Montage {
    $metas = @{}
    foreach ($el in @("earth", "ice", "air", "fire", "water")) {
        $meta = Join-Path $Raw "$el.json"
        if ((Test-Path $meta) -and (Test-Path (Join-Path $Raw "$el.avi"))) { $metas[$el] = Get-Content $meta -Raw | ConvertFrom-Json }
    }
    $inputs = @(); $index = @{}; $chains = @(); $labels = ""; $frames = 0; $n = 0
    foreach ($item in $MontagePlan) {
        $el = $item[0].Split("_")[0]
        if (-not $metas.ContainsKey($el)) { continue }
        $hl = $metas[$el].highlights | Where-Object { $_[0] -eq $item[0] } | Select-Object -First 1
        if (-not $hl) { Write-Host "montage: no highlight named $($item[0]) (skipped)"; continue }
        if (-not $index.ContainsKey($el)) { $index[$el] = $inputs.Count; $inputs += (Join-Path $Raw "$el.avi") }
        $a = [int]$hl[1] + [int]($item[1] * 60)
        $b = [Math]::Min([int]$hl[2], $a + [int]($item[2] * 60))
        if ($b - $a -lt 30) { continue }
        $chains += "[$($index[$el]):v]trim=start_frame=${a}:end_frame=${b},setpts=PTS-STARTPTS[s$n]"
        $labels += "[s$n]"; $frames += ($b - $a); $n++
    }
    if ($n -eq 0) { Write-Host "montage: nothing to cut"; return }
    $filter = ($chains -join ";") + ";${labels}concat=n=${n}:v=1:a=0[cut]"
    Encode $inputs $filter ($frames / 60.0) (Join-Path $OutDir "montage.mp4") $MontageHeight
}

# ---------------------------------------------------------------- main
if (-not $SkipRender) {
    $shadow = Build-RenderProject
    foreach ($el in $Elements) {
        if (-not (Record-Clip $el $shadow)) { Write-Host "[$el] FAILED to record" }
    }
}
foreach ($el in $Elements) { Encode-Clip $el }
Encode-Montage
Remove-Item (Join-Path $Raw "x264pass*") -ErrorAction SilentlyContinue
if (-not $KeepRaw -and -not $SkipRender) {
    Write-Host "Raw AVIs kept in $Raw (delete them, or the whole _render_project folder, when done)."
}
Write-Host "Done: $OutDir"
