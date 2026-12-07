# Timelapse Plus

```text
 _____   ___   __  __   _____   _          _      ____    ____    _____
|_   _| |_ _| |  \/  | | ____| | |        / \    |  _ \  / ___|  | ____|
  | |    | |  | |\/| | |  _|   | |       / _ \   | |_) | \___ \  |  _|
  | |    | |  | |  | | | |___  | |___   / ___ \  |  __/   ___) | | |___
  |_|   |___| |_|  |_| |_____| |_____| /_/   \_\ |_|     |____/  |_____|

                          -=[  P  L  U  S  ]=-
```

A free launcher that makes **Timelapse** (GTE Entertainment, 1996) play better on Windows 10 and 11.

It is made for the **Steam** version and should also work with the **GOG** version (same game build, not tested yet).
You need to own the game: nothing from the game is included here. The launcher patches a copy of
your own `TL.EXE` on your PC.

## What it does

| Problem in the store version | Timelapse Plus |
|---|---|
| The game switches your whole screen to 640×480 | Runs in a window; your desktop resolution stays as it is |
| The picture is tiny or blurry on modern screens | The window is scaled up by Windows, or kept pixel-sharp for an upscaler such as Magpie |
| Black screen on **Functions & Options** (Space) or **Open Saved Game** | Fixed |
| A plugged-in game controller freezes the menus | Joystick support is turned off |
| 8-bit mono sound | 16-bit stereo sound (a hidden option of the original game) |
| "Fatal error at line 4288 (code 32)" | Detects copies of the game that are still running and offers to close them |
| Screen colours or resolution stay wrong after a crash | Restored automatically when the game closes |
| **Photos in the in-game album are white or noise** | Your photos are saved as PNG files in **Pictures\Timelapse Photos** (see below) |

**Your original game files are never changed.** The launcher makes its own patched copy,
`TL_Plus.exe`, next to `TL.EXE`. Saves and photos are shared with the normal game.

## How to use

1. Download this repository (**Code → Download ZIP**) and unpack it anywhere, for example into the game folder.
2. Double-click **`Start Timelapse Plus.bat`**.
3. Keep the small text window open while you play; it tidies up when the game closes.

The launcher finds the game by itself (next to the script, in any Steam library, or in the usual GOG folders).
If it can't, start it from PowerShell with the game folder:

```powershell
.\TimelapsePlus.ps1 -GamePath "C:\Program Files (x86)\Steam\steamapps\common\Timelapse"
```

Tip: right-click `Start Timelapse Plus.bat` → **Send to → Desktop (create shortcut)** for a desktop icon.

## Your camera photos

On modern Windows the in-game **Photo Album** shows white pages or noise. The photos themselves are not lost:
the game saves them correctly in `CAMERA.FIL` in the game folder.

- **Automatically:** every time the game closes, the launcher saves all your photos as PNG files to
  **Pictures\Timelapse Photos** (`Timelapse photo 01.png`, `02`, …). Open them next to the game while you play,
  for example on a second screen or with Alt+Tab.
- **Any time:** double-click **`Export Photos.bat`**. It saves the photos and opens the folder. This also works
  for photos you took with the normal, unpatched game.
- **Live in your browser:** open **`Photo Album Viewer.html`** in Edge or Chrome and pick `CAMERA.FIL` from the
  game folder. The album updates by itself every few seconds while you play, so a new snapshot shows up right away.

## Size options

| Option | Result |
|---|---|
| *(none)* | 640×480 window, enlarged by your Windows display scaling (for example 960×720 at 150%) |
| `-Size Sharp` | Exact 640×480 pixels, for an upscaler (see below) |
| `-Size Fullscreen` | Classic full screen: the screen switches to 640×480 like the original, but with all the fixes above |

Other options: `-KeepJoystick` (leave joystick support on), `-MonoSound` (original sound).
Add options in the `.bat` file after `TimelapsePlus.ps1`, or on the PowerShell command line.

## Full screen without changing your resolution (Magpie)

The game only has 640×480 pictures, so no setting can add real detail. An upscaler can still fill your
screen with a sharp, clean picture while your desktop keeps its resolution:

1. Install [Magpie](https://github.com/Blinue/Magpie) (free, open source), for example with
   `winget install Blinue.Magpie`.
2. In Magpie, add a profile for `TL_Plus.exe` in your game folder, set **Scaling mode** to **FSR**
   and **Auto scale** to **Fullscreen scaling**.
3. Start the game with `-Size Sharp`. The launcher starts Magpie in the tray for you and brings the game
   to the front, so Magpie enlarges it automatically. If not, click the game and press **Alt+Shift+A**.

The picture keeps its 4:3 shape, so there are black bars on the sides of a 16:9 screen.
Don't use Magpie's cropping to remove the game's own black frame: the Functions & Options screen
uses the full 640×480 and would be cut off.

## Tips

- **Esc** skips a movie, **Space** opens Functions & Options, the arrow keys turn and walk.
- If the game loses focus it pauses (the window title shows `[paused]`); click on it to continue.
- **Turn Rate** in Functions & Options makes turning animations faster.

## Known issues

- In some scenes there is a short black moment (about 0.1 s) between pictures when walking.
- The in-game photo album itself still shows noise or a white page; use the exported photos or the
  viewer instead (see [Your camera photos](#your-camera-photos)).
- Antivirus programs may flag debugging tools that attach to the game; the launcher itself does not do that.

## Uninstall

Delete the `TimelapsePlus` folder, and `TL_Plus.exe` and `TL_Plus.exe.source-hash` from the game folder.
Your exported photos stay in Pictures\Timelapse Photos until you delete them. Nothing else is changed on your PC.

## How it works (for the curious)

- The game has built-in start options that the store versions never use: `-R` (don't change resolution),
  `-J` (no joystick), `-16` and `-S` (16-bit stereo sound).
- The store versions start `TL.EXE` with Windows compatibility fixes that force the 640×480 screen mode,
  so `-R` has no effect there. The copy has a different name, so the launcher can choose the
  compatibility settings itself (`256Color`, `DWM8And16BitMitigation`, and `HighDpiAware` for Sharp mode).
- The copy gets a few small changes, applied from a byte table after checking the original bytes:
  1. The game sizes its window from the screen size; a small helper answers 640×480 instead.
  2. A 15 ms timer copies the finished frame to the window once the game has stopped drawing for 0.1 s.
     Windows' 256-colour emulation drops some of the game's screen updates, which caused the black menu
     screens. Because the timer waits while the game draws, it never paints over a video.
  3. Two changes stop the game from painting Windows' system colours black and white while it runs.
- `source/build_patch.py` is the script that produced the byte table (Python, needs `keystone-engine`):
  `python build_patch.py TL.EXE patch.json [TL_Plus.exe]`.
  The patch only applies to the known release of `TL.EXE` (SHA-256 `8EC5A96C…072`); any other version is left alone.

## License

The launcher and patch script are released under the [MIT License](LICENSE).
Timelapse is © GTE Entertainment / its current rights holders; this project is not affiliated with them.
