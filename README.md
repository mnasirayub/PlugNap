![PlugNap logo](src/app.png)

# PlugNap

**Stay plugged in. Let your battery nap.**

PlugNap is a small Windows app that makes laptop batteries last longer. It stops charging at the level you choose, runs
the laptop from the charger while the battery rests, and starts charging again only when needed. It also shows battery
health and charge cycles.

Tested on the HP Victus 15 (board 8E5C) with Windows 11. Other models are not supported yet.

## Install
Double-click `Install.cmd` and answer **Yes** to the administrator prompt. The icon appears near the clock.
Remove it from Windows Settings > Apps > Installed apps > PlugNap; charging goes back to normal.

## Use
- Click the icon, then pick 80, 95 or 100%, or drag the two markers on the battery.
- Charging stops at the upper marker and starts again at the lower one (20% up to 5 points below the limit).
  While charging is stopped the laptop runs on the charger, so the battery rests and drops only slowly.
- "Use the battery down to the start level" makes the laptop run from its battery instead, with the charger still
  connected. Windows then shows "on battery" and may slow down or dim the screen. It adds charge cycles.
  It pauses during sleep, sign-out and shutdown, and when the icon near the clock is closed.
- "Charge to 100% once" is for a day away from the charger; the limit comes back by itself.
- Closing the window or hiding the icon does not stop the limit. The "Limit" switch turns it off.

## How it stays safe
- It sends only three firmware commands: normal charging, pause charging and run from battery (only if you turn that
  on). None changes BIOS settings.
- It checks that charging really stopped and warns you to unplug the charger if it did not.
- If the battery cannot be read, it goes back to normal charging.
- It sends nothing over the network and does not need Smart App Control turned off.

## Limits
- Other laptop models are not supported yet; on them it can only remind you to unplug. Ubuntu is not built yet.
- The limit is not promised while the laptop is asleep or shut down.
- This uses an HP firmware command that HP does not document publicly. A BIOS update could change it.

## Credits
Icons: [Solar](https://icon-sets.iconify.design/solar/) by 480 Design,
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). They are built in; nothing is downloaded.

## Files
`src/Core.ps1` decisions, `src/Hardware.ps1` firmware and battery, `src/Guard.ps1` background process,
`src/Tray.ps1` icon, `src/Window.ps1` window (runs only while open). The log is `C:\Program Files\PlugNap\guard.log`.
Run the tests with `powershell -ExecutionPolicy RemoteSigned -File tests\Tests.ps1`.
