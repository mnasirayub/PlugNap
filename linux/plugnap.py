"""PlugNap for Linux: sets the charge limit that the kernel offers for this laptop.

Uses only the kernel's own files under /sys. The laptop's firmware keeps the limit, so nothing has to run all the time.
"""
import argparse
import json
import os
import subprocess
import sys
from pathlib import Path

CONFIG = Path("/etc/plugnap.json")
ORIGINAL = Path("/var/lib/plugnap/original.json")
FULL_ONCE = Path("/run/plugnap-full-once")   # gone after a restart, so the limit always comes back
TRIED = Path("/run/plugnap-tried.json")     # what each battery made of the last request
DEFAULTS = {"limit": 80, "start": 75, "enabled": True}
GAP = 5


def read(path):
    try:
        return path.read_text().strip()
    except (OSError, UnicodeDecodeError):
        return None


def number(path):
    try:
        return int(read(path))
    except (TypeError, ValueError):
        return None


class Battery:
    """One laptop battery and whichever charge limit interface its driver has."""

    def __init__(self, path, sys_root=Path("/sys")):
        self.path = path
        self.end = path / "charge_control_end_threshold"
        self.start = path / "charge_control_start_threshold"
        self.types = path / "charge_types"
        modes = sorted((sys_root / "bus/platform/devices").glob("VPC2004:*/conservation_mode"))
        self.conservation = modes[0] if modes else None
        # On MSI both levels share one register, so writing the start would move the end.
        self.has_start = self.start.exists() and not (sys_root / "module/msi_ec").exists()
        if self.end.exists():
            self.kind = "levels"
        elif "Long_Life" in self.type_names():
            self.kind = "long_life"
        elif self.conservation:
            self.kind = "conservation"
        else:
            self.kind = None

    def type_names(self):
        return (read(self.types) or "").replace("[", "").replace("]", "").replace("Long Life", "Long_Life").split()

    def active_type(self):
        text = (read(self.types) or "").replace("Long Life", "Long_Life")
        return text.split("[")[1].split("]")[0] if "[" in text else None

    @property
    def percent(self):
        return number(self.path / "capacity")

    @property
    def status(self):
        return read(self.path / "status") or "Unknown"

    @property
    def cycles(self):
        return number(self.path / "cycle_count") or None

    @property
    def health(self):
        for unit in "energy", "charge":
            full, design = number(self.path / f"{unit}_full"), number(self.path / f"{unit}_full_design")
            if full and design:
                return min(100, round(full * 100 / design))
        return None

    def limit(self):
        """The active limit in percent, None for no limit, or "fixed" when the laptop does not say which."""
        if self.kind == "levels":
            value = number(self.end)
            return value if value is not None and value < 100 else None
        if self.kind == "long_life":
            return "fixed" if self.active_type() == "Long_Life" else None
        if self.kind == "conservation":
            return "fixed" if read(self.conservation) == "1" else None
        return None

    def set_limit(self, limit, start):
        """Sets the limit; 100 removes it. The laptop may round it, so read limit() afterwards."""
        if self.kind == "long_life":
            put(self.types, "Long_Life" if limit < 100 else self.normal_type())
        elif self.kind == "conservation":
            put(self.conservation, "1" if limit < 100 else "0")
        elif self.kind == "levels":
            self.set_levels(limit, start)
        else:
            raise OSError("This laptop's driver has no charge limit")

    def is_set_to(self, limit, start):
        if self.kind != "levels":
            return (self.limit() == "fixed") == (limit < 100)
        if (number(self.end) or 0) != limit:
            return False
        if "Custom" in self.type_names() and (self.active_type() == "Custom") != (limit < 100):
            return False
        return limit == 100 or not self.has_start or number(self.start) == start

    def normal_type(self):
        names = self.type_names()
        return next((n for n in ("Standard", "Adaptive", "Fast") if n in names), "Standard")

    def set_levels(self, limit, start):
        # Dell uses the levels only in its Custom mode.
        custom = "Custom" in self.type_names()
        # The start level must stay below the end level at every step.
        raising = limit > (number(self.end) or 0)
        steps = [self.put_end, self.put_start] if raising else [self.put_start, self.put_end]
        for step in steps:
            step(limit, start)
        if custom:
            put(self.types, "Custom" if limit < 100 else self.normal_type())

    def put_end(self, limit, _start):
        try:
            put(self.end, limit)
        except OSError:
            # Some laptops, such as LG, know only 80 and 100.
            if not 80 < limit < 100:
                raise
            put(self.end, 80)

    def put_start(self, _limit, start):
        if self.has_start and number(self.start) != start:
            try:
                put(self.start, start)
            except OSError:
                pass   # the end level alone still protects the battery

    def snapshot(self):
        return {"end": number(self.end), "start": number(self.start) if self.has_start else None,
                "type": self.active_type(), "conservation": read(self.conservation) if self.conservation else None}

    def restore(self, saved):
        if self.kind == "levels":
            end = saved.get("end") or 100
            start = saved.get("start")
            self.set_levels(end, start if start is not None else max(0, end - GAP))
        if self.kind in ("levels", "long_life") and saved.get("type"):
            put(self.types, saved["type"])
        if self.kind == "conservation":
            put(self.conservation, saved.get("conservation") or "0")


def put(path, value):
    with open(path, "w") as f:
        f.write(str(value))


def find_batteries(sys_root=Path("/sys")):
    found = []
    for path in sorted((sys_root / "class/power_supply").glob("*")):
        # Mice and headsets are batteries too; those have the scope "Device".
        if read(path / "type") == "Battery" and read(path / "scope") != "Device" and read(path / "present") != "0":
            found.append(Battery(path, sys_root))
    return found


def on_charger(sys_root=Path("/sys")):
    return any(read(p / "online") == "1" for p in (sys_root / "class/power_supply").glob("*") if read(p / "type") in ("Mains", "USB"))


def valid(limit, start):
    return isinstance(limit, int) and isinstance(start, int) and 50 <= limit <= 100 and 20 <= start <= limit - GAP


def load_config(path=CONFIG):
    try:
        saved = json.loads(path.read_text())
        config = {key: saved.get(key, DEFAULTS[key]) for key in DEFAULTS}
    except (OSError, ValueError, AttributeError):
        return dict(DEFAULTS)
    if not valid(config["limit"], config["start"]) or not isinstance(config["enabled"], bool):
        return dict(DEFAULTS)
    return config


def save_json(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    fresh = path.with_suffix(".new")
    fresh.write_text(json.dumps(data) + "\n")
    os.chmod(fresh, 0o644)
    fresh.replace(path)


def apply(config, batteries, full_once=FULL_ONCE, original=ORIGINAL, tried=TRIED, plugged=True):
    """Brings every battery to the wished limit. Returns the problems found."""
    usable = [b for b in batteries if b.kind]
    if not usable:
        return ["This laptop's driver has no charge limit."]
    if not original.exists():
        save_json(original, {b.path.name: b.snapshot() for b in usable})
    if full_once.exists() and (not plugged or all((b.percent or 0) >= 99 for b in usable)):
        full_once.unlink()
    limit = 100 if full_once.exists() or not config["enabled"] else config["limit"]
    start = config["start"] if limit < 100 else 100 - GAP
    try:
        last = json.loads(read(tried) or "{}")
    except ValueError:
        last = {}
    problems = []
    for b in usable:
        # Some laptops round the levels. Asking again every few minutes would only wear their memory.
        settled = last.get(b.path.name) == {"limit": limit, "start": start, "result": b.snapshot()}
        try:
            if not settled and not b.is_set_to(limit, start):
                b.set_limit(limit, start)
                last[b.path.name] = {"limit": limit, "start": start, "result": b.snapshot()}
        except OSError as error:
            problems.append(f"{b.path.name}: the limit could not be set ({error.strerror or error}).")
            continue
        if limit < 100 and b.limit() is None:
            problems.append(f"{b.path.name}: the laptop did not accept the limit.")
    save_json(tried, last)
    return problems


def conflicts(tlp_files=None, run=subprocess.run):
    """Other programs that set the same limit and would fight with this one."""
    found = []
    if tlp_files is None:
        tlp_files = [Path("/etc/tlp.conf"), *sorted(Path("/etc/tlp.d").glob("*.conf"))]
    for path in tlp_files:
        if any(line.strip().startswith(("START_CHARGE_THRESH", "STOP_CHARGE_THRESH")) for line in (read(path) or "").splitlines()):
            found.append("TLP also sets charge levels. Remove START_/STOP_CHARGE_THRESH from its settings.")
            break
    try:
        reply = run(["busctl", "--system", "get-property", "org.freedesktop.UPower", "/org/freedesktop/UPower/devices/battery_BAT0",
                     "org.freedesktop.UPower.Device", "ChargeThresholdEnabled"], capture_output=True, text=True, timeout=5)
        if reply.returncode == 0 and reply.stdout.strip() == "b true":
            found.append('Ubuntu\'s own "Preserve battery health" is on. Turn it off in Settings > Power.')
    except (OSError, subprocess.SubprocessError):
        pass
    return found


def describe(b, plugged, full_once):
    if b.kind is None:
        return "This laptop's driver has no charge limit. Unplug the charger yourself."
    if full_once:
        return "Charging to 100% once."
    limit = b.limit()
    if limit is None:
        return "The limit is off."
    if limit == "fixed":
        return "The limit is on. The laptop chooses the level." if plugged else "On battery."
    if not plugged:
        return "On battery."
    if b.status == "Charging":
        if (b.percent or 0) > limit + 2:
            return f"Still charging above {limit}%. Unplug the charger."
        return f"Charging. Stops at {limit}%."
    return "Not charging. The limit is reached." if (b.percent or 0) >= limit - GAP else "Plugged in."


def show(batteries):
    if not batteries:
        print("No battery found.")
    for b in batteries:
        print(f"{b.path.name}: {b.percent}%. {describe(b, on_charger(), FULL_ONCE.exists())}")
        print(f"  Health: {b.health if b.health is not None else '?'}%   Cycles: {b.cycles or 'not available'}")
    for text in conflicts():
        print(f"Note: {text}")


def percent(text):
    value = int(text)
    if not 20 <= value <= 100:
        raise argparse.ArgumentTypeError("must be between 20 and 100")
    return value


def main(argv=None):
    parser = argparse.ArgumentParser(prog="plugnap", description="Stops charging at the level you choose, so the battery lasts longer.")
    commands = parser.add_subparsers(dest="command")
    commands.add_parser("status", help="show the battery and the limit")
    setter = commands.add_parser("set", help="choose where charging stops, for example: plugnap set 80")
    setter.add_argument("limit", type=percent)
    setter.add_argument("--start", type=percent, help="where charging starts again, if the laptop supports it")
    commands.add_parser("on", help="turn the limit on")
    commands.add_parser("off", help="turn the limit off")
    commands.add_parser("full-once", help="charge to 100%% one time, then return to the limit")
    commands.add_parser("apply", help="set the saved limit again; used at startup")
    commands.add_parser("restore", help="put back the settings from before PlugNap; used when removing it")
    args = parser.parse_args(argv)
    batteries = find_batteries()

    if args.command in (None, "status"):
        show(batteries)
        return 0
    if os.geteuid() != 0:
        print("This needs administrator rights. Use: sudo plugnap ...", file=sys.stderr)
        return 1
    if args.command == "restore":
        saved = json.loads(read(ORIGINAL) or "{}")
        failed = False
        for b in batteries:
            if b.kind and b.path.name in saved:
                try:
                    b.restore(saved[b.path.name])
                except OSError as error:
                    failed = True
                    print(f"{b.path.name}: could not be restored ({error.strerror or error}).", file=sys.stderr)
        return int(failed)

    config = load_config()
    if args.command == "set":
        start = args.start if args.start is not None else max(20, args.limit - GAP)
        if not valid(args.limit, start):
            print("The limit must be 50 to 100, and the start level at least 5 below it.", file=sys.stderr)
            return 2
        config.update(limit=args.limit, start=start, enabled=True)
        FULL_ONCE.unlink(missing_ok=True)
    elif args.command in ("on", "off"):
        config["enabled"] = args.command == "on"
        FULL_ONCE.unlink(missing_ok=True)
    elif args.command == "full-once":
        FULL_ONCE.touch()
    if args.command in ("set", "on", "off"):
        save_json(CONFIG, config)
    problems = apply(config, batteries, plugged=on_charger())
    for text in problems:
        print(text, file=sys.stderr)
    if args.command != "apply":
        show(batteries)
    return int(bool(problems))


if __name__ == "__main__":
    sys.exit(main())
