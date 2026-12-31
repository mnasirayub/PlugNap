<div align="center">

<img src="src/app.png" alt="PlugNap logo: a sleeping battery" width="112">

# PlugNap

**Stay plugged in. Let your battery nap.**

A lightweight battery charge limiter for laptops with Windows 11 or Ubuntu.
Works with HP, Lenovo ThinkPad, Dell, ASUS and Acer models that have a charge limit, and more on Ubuntu.

[![License: GPL v3](https://img.shields.io/badge/license-GPLv3-1E8E6A)](LICENSE)
![Windows 11 and Ubuntu](https://img.shields.io/badge/platform-Windows%2011%20%7C%20Ubuntu-1E8E6A)
[![Tests](https://github.com/mnasirayub/PlugNap/actions/workflows/tests.yml/badge.svg)](https://github.com/mnasirayub/PlugNap/actions/workflows/tests.yml)

[Supported laptops](#supported-laptops) | [Install](#install) | [Use](#use) | [Safety](#safety)

<img src="docs/images/dark.png" alt="PlugNap in dark mode, holding the battery at 80%" width="300">
<img src="docs/images/light.png" alt="PlugNap in light mode, charging up to 95%" width="300">

*Windows, in dark and light mode*

<img src="docs/images/ubuntu.png" alt="PlugNap on Ubuntu, holding the battery at 80%" width="300">

*Ubuntu*

</div>

## Why PlugNap

A battery held at 100% ages faster, and that is what happens to a laptop that is always plugged in. PlugNap stops
charging at the level you choose. The laptop then runs from the charger while the battery rests.

- **Really stops charging.** It uses the laptop's own charge control and is not just a reminder to unplug.
- **Your level.** Choose where charging stops. Many laptops also let you choose where it starts again.
- **Full when you need it.** "Charge to 100% once" prepares you for a day out, then the limit comes back.
- **Battery facts.** See health, capacity and charge cycles at a glance.
- **Private.** No account, no ads, no tracking and no network access.

## Windows and Ubuntu

| | Windows 11 | Ubuntu 22.04 and later |
|---|---|---|
| Charge limit | Yes | Yes |
| Start level, if the laptop has one | Yes | Yes, with a command |
| Charge to 100% once | Yes | Yes |
| Battery health and cycles | Yes | Yes |
| Window | Yes | Yes |
| Icon near the clock and notifications | Yes | No |
| Terminal commands | No | Yes |
| Starts with the computer | Yes | Yes |

## Supported laptops

A charge limit works only if the laptop's firmware offers one. PlugNap finds out by itself and shows only what your
laptop can do.

### Windows 11

| Laptop | Levels | Status |
|---|---|---|
| HP Victus 15-fa2xxx (board 8E5C) | 50 to 100%, with a start level | Tested on the real laptop |
| HP Spectre x360 14 (8C15) and 16 (8C17), OmniBook 7 14 (8E3B) | 50 to 100%, with a start level | Not tested yet |
| Lenovo ThinkPad with Lenovo's power driver (IBMPmDrv) | 55 to 100%, with a start level from 50% | Not tested yet |
| Dell business models with BIOS charge settings | 55 to 100%, with a start level from 50% | Not tested yet |
| ASUS | 60, 80 or 100% | Not tested yet |
| Acer with battery health mode | 80 or 100% | Not tested yet |

On other laptops PlugNap sends nothing to the firmware and reminds you to unplug the charger instead.
To see your HP board number, run `(Get-CimInstance Win32_BaseBoard).Product` in PowerShell.

### Ubuntu 22.04 and later

PlugNap uses the charge limit of the Linux kernel, so it depends on the driver and the kernel version. Not every model of
a brand has one.

| Laptop | Levels | Linux kernel |
|---|---|---|
| Lenovo ThinkPad | Stop and start level | 5.9 or later |
| Dell | Stop and start level | 6.12 or later |
| Huawei | Stop and start level | 5.5 or later |
| ASUS | Stop level; some models accept only a few values | 5.4 or later |
| Samsung Galaxy Book | Stop level | 6.15 or later |
| MSI, some models | Stop level | 6.4 or later |
| System76 with open firmware | Stop and start level | 5.16 or later |
| LG | 80 or 100% | 5.18 or later |
| Toshiba | 80 or 100% | 6.1 or later |
| Lenovo IdeaPad | On or off; the laptop chooses the level | 4.14 or later |

To see your kernel version, run `uname -r`. **HP Victus and Omen have no such driver yet,** so there the limit works on
Windows only.

The Ubuntu version is tested automatically on Ubuntu 22.04 and 24.04 with a simulated battery, not yet on a real laptop.

> [!TIP]
> Does it work on your laptop? Please [open an issue](https://github.com/mnasirayub/PlugNap/issues) with the model and the
> result, so this list can grow.

## Install

### Windows

```powershell
git clone https://github.com/mnasirayub/PlugNap.git
cd PlugNap
.\Install.cmd
```

Answer **Yes** to the administrator prompt. The PlugNap icon appears near the clock and starts with Windows.

**Using the ZIP download?** Windows blocks downloaded scripts. Before extracting, right-click the ZIP, choose
**Properties**, tick **Unblock** and press **OK**. Then extract it and double-click `Install.cmd`.

**ThinkPads** need Lenovo's power driver, which is normally already installed. PlugNap uses a small helper to reach it. If
Smart App Control blocks that helper, PlugNap can only remind you to unplug.

**To remove it,** open Settings > Apps > Installed apps > PlugNap > Uninstall. Charging goes back to normal.

### Ubuntu

```bash
git clone https://github.com/mnasirayub/PlugNap.git
cd PlugNap
sudo ./linux/install.sh
```

Open **PlugNap** from your apps, or use the terminal:

```bash
plugnap                          # show the battery and the limit
sudo plugnap set 80              # stop charging at 80%
sudo plugnap set 80 --start 60   # and start again at 60%
sudo plugnap full-once           # charge to 100% one time
sudo plugnap off                 # turn the limit off
```

If your laptop has no charge limit driver, the installer says so and installs nothing.

**To remove it,** run `sudo /usr/lib/plugnap/uninstall.sh`. Your earlier charge settings come back.

## Use

On Windows, click the icon near the clock to open the window. Controls your laptop does not support are hidden.

| Control | What it does |
|---|---|
| **Limit** | Turns the charge limit on or off |
| **80 / 95 / 100%** | Sets where charging stops. 80% is the gentlest |
| **Markers on the battery** | Set your own stop and start levels |
| **Charge to 100% once** | Fills the battery one time, then returns to your limit |
| **Use the battery down to the start level** | HP only: runs from the battery although the charger is connected. Off by default |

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

On HP laptops a small background task pauses and resumes charging itself. On other laptops the firmware keeps the limit;
PlugNap sets it and checks that it stays. On Windows the icon and the window only show the state and pass on your choices,
so they need no administrator rights. On Ubuntu each change asks for your password.

## Safety

- It uses only interfaces confirmed in the Linux kernel, vendor documentation or established open-source tools.
- On HP laptops, commands are sent only on the boards listed above. Other brands are used only if the laptop reports the feature.
- It checks the result and warns you if charging does not stop. If a laptop refuses the limit, it stops asking.
- On HP laptops, charging goes back to normal if the battery cannot be read.
- Uninstalling removes the limit first, and stops if that fails. On Windows, Dell laptops then use
  their Adaptive mode and ThinkPads their automatic mode.
- It never asks for a BIOS password. Dell laptops with one keep their settings.

> [!IMPORTANT]
> Some of these firmware interfaces are not publicly documented by the makers, and a BIOS update could change them. PlugNap
> is an independent project, not affiliated with any laptop maker, and comes without warranty.

## Known limits

- On HP laptops the limit has not been tested while the laptop is asleep or shut down.
- Do not use it together with another tool that sets the limit, such as Lenovo Vantage, MyASUS, Dell Power Manager or
  TLP. On Ubuntu, PlugNap warns you about TLP and Ubuntu's own battery setting.
- On ThinkPads with two batteries, the Windows version limits only the first one.
- Some laptops stop near 80% by themselves even without a limit. One ThinkPad P14s was reported to do so.

## Development

Windows uses PowerShell 5.1 and WPF, Ubuntu uses Python 3 and GTK 4. There is nothing to build.

```bash
powershell -ExecutionPolicy RemoteSigned -File tests\Tests.ps1   # Windows
python3 tests/test_linux.py                                     # Ubuntu
```

| File | Role |
|---|---|
| `src/Core.ps1` | Windows: decides when to charge |
| `src/Hardware.ps1` | Windows: talks to each brand's firmware |
| `src/Guard.ps1`, `src/Tray.ps1`, `src/Window.ps1` | Windows: background task, icon and window |
| `linux/plugnap.py`, `linux/window.py` | Ubuntu: commands and window |
| `tests/` | Tests with simulated laptops |

The Windows log is at `C:\Program Files\PlugNap\guard.log`. Bug reports are welcome; please include your laptop model and mainboard.

## License

[GPL-3.0](LICENSE). Third-party material is listed in [NOTICE.md](NOTICE.md).
