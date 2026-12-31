<div align="center">

<img src="src/app.png" alt="PlugNap logo: a sleeping battery" width="112">

# PlugNap

**Stay plugged in. Let your battery nap.**

A lightweight battery charge limiter for HP Victus laptops on Windows 11.

[![License: GPL v3](https://img.shields.io/badge/license-GPLv3-1E8E6A)](LICENSE)
![Platform: Windows 11](https://img.shields.io/badge/platform-Windows%2011-1E8E6A)
![PowerShell 5.1](https://img.shields.io/badge/PowerShell-5.1-1E8E6A)

[Install](#install) | [Use](#use) | [Safety](#safety) | [Supported laptops](#supported-laptops)

<img src="docs/images/dark.png" alt="PlugNap in dark mode, holding the battery at 80%" width="300">
<img src="docs/images/light.png" alt="PlugNap in light mode, charging up to 95%" width="300">

</div>

## Why PlugNap

A battery held at 100% ages faster, and that is what happens to a laptop that is always plugged in. PlugNap stops
charging at the level you choose. The laptop then runs from the charger while the battery rests.

- **Really stops charging.** It uses the laptop's own firmware switch and is not just a reminder to unplug.
- **Your levels.** Pick 80, 95 or 100%, or drag the markers to choose where charging stops and starts again.
- **Full when you need it.** "Charge to 100% once" prepares you for a day out, then the limit comes back.
- **Battery facts.** See health, capacity and charge cycles at a glance.
- **Private.** No account, no ads, no tracking and no network access.

## Supported laptops

| Laptop | Mainboard | Status |
|---|---|---|
| HP Victus 15-fa2xxx | 8E5C | Tested on Windows 11 |
| Any other model | | Charging is not controlled; PlugNap sends no firmware commands |

Check your mainboard in PowerShell:

```powershell
(Get-CimInstance Win32_BaseBoard).Product
```

## Install

```powershell
git clone https://github.com/mnasirayub/PlugNap.git
cd PlugNap
.\Install.cmd
```

Answer **Yes** to the administrator prompt. The PlugNap icon appears near the clock and starts with Windows.

**Using the ZIP download?** Windows blocks downloaded scripts. Before extracting, right-click the ZIP, choose
**Properties**, tick **Unblock** and press **OK**. Then extract it and double-click `Install.cmd`.

**To remove it,** open Settings > Apps > Installed apps > PlugNap > Uninstall. Charging goes back to normal.

## Use

Click the icon near the clock to open the window.

| Control | What it does |
|---|---|
| **Limit** | Turns the charge limit on or off |
| **80 / 95 / 100%** | Sets where charging stops. 80% is the gentlest |
| **Markers on the battery** | Set your own stop and start levels |
| **Charge to 100% once** | Fills the battery one time, then returns to your limit |
| **Use the battery down to the start level** | Runs from the battery although the charger is connected. Off by default |

The limit keeps working when the window is closed.

> [!NOTE]
> Using the battery while plugged in adds charge cycles, and Windows may dim the screen or reduce performance.
> Leave it off for the longest battery life.

## How it works

```mermaid
flowchart LR
    A[Charging] -->|Stop level reached| B[Charging paused<br>Laptop runs from the charger]
    B -->|Drops to the start level| A
```

A small background task checks the battery every 15 seconds. The icon and the window only show its state and send it
your choices, so they need no administrator rights.

## Safety

- Firmware commands are sent only on mainboards the app was tested on.
- Only three commands exist in the code: charge normally, pause charging and run from the battery.
- After pausing, it checks that charging really stopped and warns you if it did not.
- If the battery cannot be read, charging goes back to normal.
- Uninstalling first restores normal charging, and stops if that fails.

> [!IMPORTANT]
> HP does not publicly document this firmware switch, and a BIOS update could change it. PlugNap is an independent
> project, not affiliated with HP, and comes without warranty.

## Known limits

- The limit has not been tested while the laptop is asleep or shut down.
- Ubuntu is planned but not built yet.

## Development

Built with Windows PowerShell 5.1 and WPF. There is nothing to compile and there are no dependencies.

```powershell
powershell -ExecutionPolicy RemoteSigned -File tests\Tests.ps1
```

| File | Role |
|---|---|
| `src/Core.ps1` | Decides when to charge, pause or use the battery |
| `src/Hardware.ps1` | Talks to the firmware and reads the battery |
| `src/Guard.ps1` | Background task |
| `src/Tray.ps1`, `src/Window.ps1` | Icon and window |
| `tests/Tests.ps1` | Tests, run against a simulated laptop |

The log is at `C:\Program Files\PlugNap\guard.log`. Bug reports are welcome; please include your laptop model and mainboard.

## License

[GPL-3.0](LICENSE). Icons are from [Solar](https://icon-sets.iconify.design/solar/) by 480 Design, adapted under
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
