<#
.SYNOPSIS
    Timelapse Plus - a launcher that makes Timelapse (GTE Entertainment, 1996) run better
    on Windows 10/11, for the Steam and GOG versions.

.DESCRIPTION
    - Runs the game in a 640x480 window instead of switching your screen to 640x480.
    - Lets Windows scale that window up (or keeps it pixel-sharp for upscalers like Magpie).
    - Turns joystick support off, so plugged-in game controllers no longer freeze the menus.
    - Fixes the black Functions & Options / Open Saved Game screens.
    - Uses 16-bit stereo sound (built-in game options the store versions never switch on).
    - Never changes the original game files: it makes its own patched copy, TL_Plus.exe,
      next to TL.EXE. Delete TL_Plus.exe to undo everything.
    - Restores Windows' system colours and screen resolution when the game closes,
      even if it crashes.

.PARAMETER GamePath
    Folder that contains TL.EXE. Optional: the script looks next to itself, then in all
    Steam libraries, then in common GOG folders.

.PARAMETER Size
    Windows  (default) - Windows scales the 640x480 window by your display scaling (e.g. 150%).
    Sharp              - exact 640x480 pixels; best together with an upscaler such as Magpie.
    Fullscreen         - classic mode: the screen switches to 640x480 like the original game.

.PARAMETER KeepJoystick
    Leave joystick support on (by default it is turned off).

.PARAMETER MonoSound
    Use the game's original 8-bit mono sound.

.PARAMETER ExportPhotos
    Only save the in-game camera photos as PNG files (Pictures\Timelapse Photos) and exit.
    This also happens automatically every time the game closes.

.EXAMPLE
    .\TimelapsePlus.ps1
    .\TimelapsePlus.ps1 -Size Sharp
    .\TimelapsePlus.ps1 -ExportPhotos
    .\TimelapsePlus.ps1 -GamePath "C:\Program Files (x86)\Steam\steamapps\common\Timelapse"
#>
[CmdletBinding()]
param(
    [string]$GamePath,
    [ValidateSet('Windows', 'Sharp', 'Fullscreen')][string]$Size = 'Windows',
    [switch]$KeepJoystick,
    [switch]$MonoSound,
    [switch]$ExportPhotos
)

$ErrorActionPreference = 'Stop'
$Version = '1.4'

# Known build of TL.EXE (Steam + GOG releases) that the patch below was made for.
$KnownHash = '8EC5A96CEBDFB63E3F4A62C9CF7017F4BFE7CE3EE7D5E2D1BE2ADD413601A072'
$PlusName  = 'TL_Plus.exe'

# Patch for the copy (offsets are file offsets in TL.EXE):
#  1. Window size: the game asks Windows for the screen size and makes its window that big.
#     A tiny helper now answers 640x480, so the game gets a normal 640x480 window.
#  2. A 15 ms timer copies the finished frame to the window once the game has stopped drawing
#     for 0.1 s. Windows' 256-colour emulation drops some of the game's screen updates (black
#     Functions / Open screens); this fixes it without painting over videos.
#  3. The game painted all Windows system colours black/white while running (the store
#     versions hide this with a GOG compatibility fix); the copy no longer does that.
$Patches = @(
    @{ Offset = 23206;  Old = '8B3D30E64800';   New = 'BF3096450090' }    # cover window: use 640x480 helper
    @{ Offset = 259501; Old = '8B3530E64800';   New = 'BE3096450090' }    # main window: use 640x480 helper
    @{ Offset = 259825; Old = '6A74E868260000'; New = 'E9BB9301009090' }  # after window creation: start redraw timer
    @{ Offset = 21136;  Old = '68';             New = 'C3' }              # don't set system colours to black/white
    @{ Offset = 21056;  Old = '68C8';           New = 'EB10' }            # don't "restore" system colours from an empty table
    @{ Offset = 363056; Old = ('00' * 197)
       New = '8B44240485C0740B83F801740EFF2530E64800B880020000C20400B8E0010000C204000000000000E0018002FF15A8E748002B05F0F7480083F8647241FF35F0F74800565781EC80000000FCBE6824460089E7B91F000000F3A56854964500E88C3CFFFF83C40454E8B309FBFF83C40481C4800000005F5E8F05F0F74800C21000A194E44800A3F4F74800C70594E44800E4964500685C9645006A0F684154000057FF153CE748006A74E88192FEFFE9146CFEFFFF15A8E74800A3F0F74800FF25F4F74800' }  # new code (helper, timer, video check)
    @{ Offset = 384;    Old = '26860500';       New = 'F5860500' }        # code section size, to include the new code
)

function Write-Step($text) { Write-Host "  $text" }

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class TLPlusNative {
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern int  GetSystemMetrics(int i);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int hh, uint flags);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
    [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
    [DllImport("user32.dll")] public static extern bool SetSysColors(int n, int[] elements, uint[] values);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern int ChangeDisplaySettingsExW(string device, IntPtr mode, IntPtr hwnd, int flags, IntPtr param);
    public struct RECT { public int Left, Top, Right, Bottom; }
}
'@

function Find-Timelapse {
    $candidates = New-Object System.Collections.Generic.List[string]
    if ($GamePath) { $candidates.Add($GamePath) }
    $candidates.Add($PSScriptRoot)
    # Steam: every library listed in libraryfolders.vdf
    $steam = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
    if ($steam) {
        $vdf = Join-Path $steam 'steamapps\libraryfolders.vdf'
        $libs = @($steam)
        if (Test-Path $vdf) {
            $libs += Select-String -Path $vdf -Pattern '"path"\s+"([^"]+)"' | ForEach-Object { $_.Matches[0].Groups[1].Value -replace '\\\\', '\' }
        }
        foreach ($lib in $libs | Select-Object -Unique) { $candidates.Add((Join-Path $lib 'steamapps\common\Timelapse')) }
    }
    # GOG: registry entries and the usual folders
    foreach ($key in 'HKLM:\SOFTWARE\WOW6432Node\GOG.com\Games', 'HKLM:\SOFTWARE\GOG.com\Games') {
        Get-ChildItem $key -ErrorAction SilentlyContinue | ForEach-Object {
            $p = Get-ItemProperty $_.PSPath
            if ($p.gameName -like '*Timelapse*' -and $p.path) { $candidates.Add($p.path) }
        }
    }
    $candidates.Add('C:\GOG Games\Timelapse')
    $candidates.Add('C:\Program Files (x86)\GOG Galaxy\Games\Timelapse')
    foreach ($c in $candidates) {
        if ($c -and (Test-Path (Join-Path $c 'TL.EXE'))) { return (Resolve-Path $c).Path }
    }
    return $null
}

function Restore-SystemColours {
    # Re-applies the user's saved Windows colours (only matters if the game ever changed them).
    $map = [ordered]@{ Scrollbar=0; Background=1; ActiveTitle=2; InactiveTitle=3; Menu=4; Window=5; WindowFrame=6; MenuText=7; WindowText=8; TitleText=9; ActiveBorder=10; InactiveBorder=11; AppWorkspace=12; Hilight=13; HilightText=14; ButtonFace=15; ButtonShadow=16; GrayText=17; ButtonText=18; InactiveTitleText=19; ButtonHilight=20; ButtonDkShadow=21; ButtonLight=22; InfoText=23; InfoWindow=24; ButtonAlternateFace=25; HotTrackingColor=26; GradientActiveTitle=27; GradientInactiveTitle=28; MenuHilight=29; MenuBar=30 }
    $reg = Get-ItemProperty 'HKCU:\Control Panel\Colors' -ErrorAction SilentlyContinue
    if (-not $reg) { return }
    $elements = @(); $values = @()
    foreach ($name in $map.Keys) {
        $v = $reg.$name
        if ($v -match '^\s*(\d+)\s+(\d+)\s+(\d+)\s*$') {
            $elements += $map[$name]
            $values += [uint32]([int]$Matches[1] + 256 * [int]$Matches[2] + 65536 * [int]$Matches[3])
        }
    }
    if ($elements.Count) { [void][TLPlusNative]::SetSysColors($elements.Count, [int[]]$elements, [uint32[]]$values) }
}

function Reset-DisplayMode {
    # Puts every screen back to the resolution saved in Windows' display settings.
    Add-Type -AssemblyName System.Windows.Forms
    foreach ($screen in [System.Windows.Forms.Screen]::AllScreens) {
        [void][TLPlusNative]::ChangeDisplaySettingsExW($screen.DeviceName, [IntPtr]::Zero, [IntPtr]::Zero, 0, [IntPtr]::Zero)
    }
}

function Export-TimelapsePhotos([string]$dir) {
    # The in-game photo album can't show the photos on modern Windows, but they are saved
    # correctly in CAMERA.FIL. This writes each one as a PNG to Pictures\Timelapse Photos.
    # CAMERA.FIL: uint32 table at 0x400 (entries 1..39 = offsets of photo records). Record:
    # uint32 slot, uint32 size (0x13404), uint32 extra, 256 x 8-byte Mac ColorSpec
    # (u16 index, u16 R, G, B), then 320x240 8-bit pixels stored column by column (x*240 + y).
    $fil = Join-Path $dir 'CAMERA.FIL'
    if (-not (Test-Path $fil)) { return 0 }
    Add-Type -AssemblyName System.Drawing
    $b = [IO.File]::ReadAllBytes($fil)
    $out = Join-Path ([Environment]::GetFolderPath('MyPictures')) 'Timelapse Photos'
    $count = 0
    for ($i = 1; $i -lt 40; $i++) {
        $p = 0x400 + $i * 4
        if ($p + 4 -gt $b.Length) { break }
        $o = [BitConverter]::ToUInt32($b, $p)
        if ($o -eq 0 -or $o + 0x0C + 0x800 + 76800 -gt $b.Length) { continue }
        $slot = [BitConverter]::ToUInt32($b, $o); $size = [BitConverter]::ToUInt32($b, $o + 4)
        if ($slot -lt 1 -or $slot -gt 64 -or $size -ne 0x13404) { continue }
        $pal = New-Object byte[] 768
        for ($c = 0; $c -lt 256; $c++) {
            $q = $o + 0x0C + $c * 8
            $pal[$c * 3] = $b[$q + 3]; $pal[$c * 3 + 1] = $b[$q + 5]; $pal[$c * 3 + 2] = $b[$q + 7]   # high bytes of R, G, B
        }
        $px = $o + 0x0C + 0x800
        $bmp = New-Object System.Drawing.Bitmap 320, 240, ([System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
        $lock = $bmp.LockBits((New-Object System.Drawing.Rectangle 0, 0, 320, 240), [System.Drawing.Imaging.ImageLockMode]::WriteOnly, $bmp.PixelFormat)
        $rgb = New-Object byte[] ($lock.Stride * 240)
        for ($y = 0; $y -lt 240; $y++) {
            $row = $y * $lock.Stride
            for ($x = 0; $x -lt 320; $x++) {
                $ci = $b[$px + $x * 240 + $y] * 3; $k = $row + $x * 3
                $rgb[$k] = $pal[$ci + 2]; $rgb[$k + 1] = $pal[$ci + 1]; $rgb[$k + 2] = $pal[$ci]   # BGR
            }
        }
        [Runtime.InteropServices.Marshal]::Copy($rgb, 0, $lock.Scan0, $rgb.Length)
        $bmp.UnlockBits($lock)
        if ($count -eq 0) { New-Item -ItemType Directory -Force $out | Out-Null }
        $bmp.Save((Join-Path $out ("Timelapse photo {0:D2}.png" -f $slot)), [System.Drawing.Imaging.ImageFormat]::Png)
        $bmp.Dispose()
        $count++
    }
    if ($count) { Write-Host "Saved $count camera photo(s) to $out" }
    return $count
}

function Get-HexBytes([string]$hex) {
    $bytes = New-Object byte[] ($hex.Length / 2)
    for ($i = 0; $i -lt $bytes.Length; $i++) { $bytes[$i] = [Convert]::ToByte($hex.Substring($i * 2, 2), 16) }
    return ,$bytes
}

function New-PlusExe([string]$dir) {
    $src = Join-Path $dir 'TL.EXE'
    $dst = Join-Path $dir $PlusName
    $hash = (Get-FileHash $src -Algorithm SHA256).Hash
    if ($hash -ne $KnownHash) {
        throw "This TL.EXE is a version I don't know (SHA-256 $hash). The patch is only made for the Steam/GOG release. Nothing was changed."
    }
    $data = [IO.File]::ReadAllBytes($src)
    foreach ($p in $Patches) {
        $old = Get-HexBytes $p.Old; $new = Get-HexBytes $p.New
        for ($i = 0; $i -lt $old.Length; $i++) {
            if ($data[$p.Offset + $i] -ne $old[$i]) { throw "Unexpected bytes at offset $($p.Offset); TL.EXE does not match. Nothing was changed." }
        }
        [Array]::Copy($new, 0, $data, $p.Offset, $new.Length)
    }
    [IO.File]::WriteAllBytes($dst, $data)
    Set-Content -Path "$dst.source-hash" -Value "$hash $Version" -Encoding ASCII
}

function Wait-GameWindow([int]$processId, [int]$timeoutSec = 30) {
    $deadline = (Get-Date).AddSeconds($timeoutSec)
    while ((Get-Date) -lt $deadline) {
        $p = Get-Process -Id $processId -ErrorAction SilentlyContinue
        if (-not $p) { return $null }
        if ($p.MainWindowHandle -ne [IntPtr]::Zero -and $p.MainWindowTitle -like 'TimeLapse*') { return $p }
        Start-Sleep -Milliseconds 300
    }
    return $null
}

function Set-GameInFront([IntPtr]$h) {
    # Windows only lets the active program hand over the focus; a short Alt tap makes that allowed.
    [TLPlusNative]::keybd_event(0x12, 0, 0, [UIntPtr]::Zero)
    [TLPlusNative]::keybd_event(0x12, 0, 2, [UIntPtr]::Zero)
    if ([TLPlusNative]::IsIconic($h)) { [void][TLPlusNative]::ShowWindow($h, 9) }
    [void][TLPlusNative]::BringWindowToTop($h)
    [void][TLPlusNative]::SetForegroundWindow($h)
}

# ---------------------------------------------------------------------------------------------
Write-Host ""
Write-Host "Timelapse Plus $Version"
Write-Host ""

[void][TLPlusNative]::SetProcessDPIAware()

$dir = Find-Timelapse
if (-not $dir) {
    Write-Host "Could not find Timelapse (TL.EXE). Put this script in the game folder, or run:" -ForegroundColor Yellow
    Write-Host "    .\TimelapsePlus.ps1 -GamePath ""C:\path\to\Timelapse"""
    exit 1
}
Write-Step "Game folder: $dir"

if ($ExportPhotos) {
    if (-not (Export-TimelapsePhotos $dir)) { Write-Host "No camera photos found in CAMERA.FIL yet." }
    exit 0
}

# Old copies of the game that are still running (often invisible) block a new start
# with "Fatal error at line 4288 (code 32)".
$running = Get-Process -Name 'TL', 'TL_Plus' -ErrorAction SilentlyContinue |
    Where-Object { $_.Path -and ($_.Path -like "$dir\*") }
if ($running) {
    Write-Host ""
    Write-Host "Timelapse is already running ($($running.Count) copy/copies). Running copies block a new start." -ForegroundColor Yellow
    $answer = Read-Host "Close them now? Unsaved progress in them is lost. (y/n)"
    if ($answer -notmatch '^(y|yes|j|ja|e|evet)$') { Write-Host "Nothing started."; exit 1 }
    $running | Stop-Process -Force
    Start-Sleep -Seconds 2
    Restore-SystemColours
    Reset-DisplayMode
}

# Build (or rebuild after a game update) the patched copy.
$plus = Join-Path $dir $PlusName
$srcHash = (Get-FileHash (Join-Path $dir 'TL.EXE') -Algorithm SHA256).Hash
$madeFrom = if (Test-Path "$plus.source-hash") { (Get-Content "$plus.source-hash" -ErrorAction SilentlyContinue | Select-Object -First 1) } else { '' }
if (-not (Test-Path $plus) -or $madeFrom -ne "$srcHash $Version") {
    Write-Step "Creating $PlusName (the original TL.EXE is not changed)..."
    try { New-PlusExe $dir } catch { Write-Host "  $($_.Exception.Message)" -ForegroundColor Red; exit 1 }
}

# Game options and Windows compatibility settings for the copy.
$gameArgs = @()
if ($Size -ne 'Fullscreen') { $gameArgs += '-r' }   # don't change the screen resolution
if (-not $KeepJoystick)     { $gameArgs += '-j' }   # no joystick support
if (-not $MonoSound)        { $gameArgs += '-16'; $gameArgs += '-s' }   # 16-bit stereo sound

$layers = @('256Color', 'DWM8And16BitMitigation')
if ($Size -eq 'Sharp') { $layers += 'HighDpiAware' }
$env:__COMPAT_LAYER = ($layers -join ' ')

$magpieRunning = $false
if ($Size -eq 'Sharp') {
    # Start Magpie (free upscaler) in the tray if it is installed and not already running.
    if (Get-Process Magpie -ErrorAction SilentlyContinue) { $magpieRunning = $true }
    else {
        $magpie = @(
            (Get-ChildItem "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\Blinue.Magpie*\Magpie.exe" -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty FullName),
            "$env:ProgramFiles\Magpie\Magpie.exe", "$env:LOCALAPPDATA\Programs\Magpie\Magpie.exe",
            "$env:USERPROFILE\scoop\apps\magpie\current\Magpie.exe"
        ) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
        if ($magpie) {
            $mp = Start-Process -FilePath $magpie -ArgumentList '-t' -WorkingDirectory (Split-Path $magpie) -PassThru
            # Magpie may open its settings window; close it so it doesn't take the focus (Magpie stays in the tray).
            for ($i = 0; $i -lt 60; $i++) {
                Start-Sleep -Milliseconds 250
                $mp.Refresh()
                if ($mp.MainWindowHandle -ne [IntPtr]::Zero) { [void]$mp.CloseMainWindow(); break }
            }
            Start-Sleep -Milliseconds 500
            $magpieRunning = $true
        }
    }
}

Write-Step "Mode: $Size   Options: $($gameArgs -join ' ')"
$proc = Start-Process -FilePath $plus -ArgumentList $gameArgs -WorkingDirectory $dir -PassThru
Remove-Item Env:\__COMPAT_LAYER -ErrorAction SilentlyContinue

$game = Wait-GameWindow $proc.Id
if ($game -and $Size -ne 'Fullscreen') {
    $h = $game.MainWindowHandle
    if ([TLPlusNative]::IsIconic($h)) { [void][TLPlusNative]::ShowWindow($h, 9) }
    $r = New-Object TLPlusNative+RECT
    [void][TLPlusNative]::GetWindowRect($h, [ref]$r)
    $w = $r.Right - $r.Left; $ht = $r.Bottom - $r.Top
    $sw = [TLPlusNative]::GetSystemMetrics(0); $sh = [TLPlusNative]::GetSystemMetrics(1)
    [void][TLPlusNative]::SetWindowPos($h, [IntPtr]::Zero, [int](($sw - $w) / 2), [int](($sh - $ht) / 2), 0, 0, 0x0001 -bor 0x0004)
}
if ($game) {
    # The game pauses and minimizes itself when it isn't in front (and Magpie only enlarges the
    # window in front), so keep it in front while it starts up.
    $h = $game.MainWindowHandle
    for ($i = 0; $i -lt 16; $i++) {
        if ($proc.HasExited) { break }
        if ([TLPlusNative]::GetForegroundWindow() -ne $h) { Set-GameInFront $h }
        Start-Sleep -Milliseconds 500
    }
    # Hide Magpie's settings window if it opened late; scaling keeps running from the tray.
    Get-Process Magpie -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -eq 'Magpie' } | ForEach-Object { [void]$_.CloseMainWindow() }
}

Write-Host ""
Write-Host "Playing. Tips: Space = Functions & Options, Esc = skip a movie."
Write-Host "If the game pauses (title shows [paused]) click on it to continue."
if ($Size -eq 'Sharp') {
    if ($magpieRunning) { Write-Host "Magpie is running. If the game isn't enlarged by itself, click it and press Alt+Shift+A." }
    else { Write-Host "Sharp mode: start Magpie or Lossless Scaling and use its hotkey on the game window to enlarge it." }
}
Write-Host "Keep this window open; it tidies up when the game closes."

$proc.WaitForExit()

# Safety net: undo anything the game may have left behind.
Restore-SystemColours
if ($Size -eq 'Fullscreen') { Reset-DisplayMode }
Write-Host "Timelapse closed. Windows colours and screen resolution are back to normal."
try { [void](Export-TimelapsePhotos $dir) } catch { Write-Host "Could not save the camera photos: $($_.Exception.Message)" -ForegroundColor Yellow }
