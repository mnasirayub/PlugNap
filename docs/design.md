# PlugNap: design (approved 2026-12-31)

**Why:** the owner's laptop stays on the charger; charging must really stop at a limit so the battery is not
held full. Small, fast, professional, and never harmful.

**Hardware (measured on this laptop):** HP Victus 15-fa2xxx, board 8E5C, BIOS F.07. HP WMI
`root\wmi:hpqBIntM`, CommandType `0x2B`, Sign `SECU`. Read = Command 1 via `hpqBIOSInt4`; write = Command 2
via `hpqBIOSInt0`; both need administrator rights. Normal = `00 00 00 00`, inhibit = `00 05 00 00`.
Read-back byte 0: 0/1/2 not inhibited, 3/4/5 inhibited. Inhibit took charging from 19.2 W to 0 W for 60 s with
0 W battery discharge; normal charging came back within 20 s.

## Goals
- Default limit 95 %, user range 50-100 %, presets 80/95/100. Resume 5 points below the limit.
- Limit 100 % also stops charging once full. "Charge to 100 % once" returns to the limit afterwards.
- Show percentage, health (full / design capacity), cycles, power state.
- Work without the window open; start with Windows.

## Safety rules
- Only the normal, inhibit and opt-in run-from-battery payloads exist in the code. No hold or ship-mode command.
- HP commands are sent only on listed mainboards: 8E5C (tested here), 8C15, 8C17 and 8E3B (from the Linux hp-wmi driver).
- Never write unless the firmware answered a read with rc 0 and a known mode.
- Unknown battery state, disabled limit, service stop and uninstall all mean normal charging.
- Every inhibit is verified against real charging; persistent failure shows "unplug the charger".
- The service is the only privileged part; users can send it only a few validated commands.

## Change after approval
Smart App Control (on, kept on) blocks unsigned exe files, so the app is PowerShell scripts run by Windows itself.
A SYSTEM scheduled task replaces the Windows service. Limit, safety rules and design are unchanged.

## Added on the owner's request
Adjustable start level, and an opt-in "run from battery" (`00 02 00 00`) between limit and start level. This replaces
the earlier "no discharge command" rule. Tested on this laptop for 24 s: Windows reported no charger, 24-53 W came from the
battery, and normal charging returned in 6 s. It needs a call from the tray icon every 25 s, so it ends when the
laptop sleeps, the user signs out or the icon closes; a restarted guard always clears it.

## More laptops
ASUS, Acer and Dell keep the limit in their firmware, so `LimitGuard` only sets and checks it. Sources: Linux asus-wmi and
G-Helper (ASUS), the kernel's acer-wmi-battery documentation (Acer), Linux dell-wmi-sysman and dell-laptop (Dell).
ThinkPads have no script interface, so a small helper calls Lenovo's own driver `IBMPmDrv`. The call numbers are the same in
five independent tools (wesmar/lbm, leozhaozheng/thinkpad-battery-control, Snicertenu/ThinkCharge, satriazoid/Cutoff,
pavel0887-sys/BatteryLimit), and the payloads match Linux thinkpad_acpi. Every level is read back after writing.
Left out on Windows: other Lenovo laptops, LG, Samsung, MSI and Surface (no confirmed script interface), Huawei (needs a guess between two
command formats) and HP's Battery Health Manager (no confirmed fixed level).

## Ubuntu
Plain kernel files under `/sys`: charge thresholds, else the `Long_Life` charge type, else Lenovo's conservation mode.
A systemd service sets the limit at startup and after sleep; a timer checks it every five minutes. A level that the laptop
rounds is written once, not again and again. The first settings are saved and come back when it is removed.

## Approaches
1. C#/.NET Framework, built into Windows: tiny, nothing to install. **Chosen at first; replaced, see above.** Ubuntu is separate code.
2. Rust: shared code, but new toolchain and more work.
3. Existing third-party tool: immediate, but unofficial and not the owner's design.

## Non-goals / limits
- HP laptops on Ubuntu: mainline Linux has no charge limit for Victus and Omen.
- Limiting while shut down or asleep is not promised until tested.
