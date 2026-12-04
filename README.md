# tv-control

Brightness control for the bedroom Samsung S95C, from Apple Home.

- `tvbridge.py` runs on the Windows PC and shows the TV in Apple Home as a light, "TV Brightness".
  Scenes: Night 1% (TV 0), Dim 20% (TV 10), Normal 70% (TV 35), Max 100% (TV 50).
  Pressing mute twice on the remote (mute, then unmute within 3 s) also steps.
  "TV Brightness Step" is a button that cycles Night > Dim > Normal > Max (use it in one scene).
  It re-applies your level when the TV changes picture mode (SDR/HDR/game) and starts at Night
  if the TV is switched on between 23:00 and 07:00.
- `install.ps1` is the one-paste installer (admin PowerShell). Built from `tvbridge.py` by `build_installer.py`.
- `tv-test.ps1` finds the TV, pairs, and tests brightness. `tvctl.py` is the same as a Python command line tool.

Needs: TV setting IP Remote on (Settings > All Settings > Connection > Network > Expert Settings).
Settings live in `%USERPROFILE%\tv-control\config.json` on the PC; logs in `tvbridge.log` next to it.
