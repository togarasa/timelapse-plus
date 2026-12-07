# Changelog

## 1.3
- The window is repainted 0.1 s after the game stops drawing (was 0.15 s, and 0.4 s in 1.1),
  so the black moment between pictures is shorter. Videos still don't flicker.

## 1.2
- Faster repaint timer (50 ms) so screen changes appear sooner.

## 1.1
- Fixed flickering videos: the repaint timer now waits while the game is drawing.
- With `-Size Sharp`, starts Magpie if it is installed and keeps the game in front, so Magpie can enlarge it.

## 1.0
- First version: windowed mode, sharp and full-screen modes, black menu screen fix, joystick off,
  16-bit stereo sound, leftover-process check, colour and resolution restore.
