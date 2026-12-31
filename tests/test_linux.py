"""Tests for the Linux version. They run against a made-up /sys folder, so no real battery is touched."""
import errno
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).parent.parent / "linux"))
import plugnap  # noqa: E402


class Laptop(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        self.sys = self.root / "sys"
        self.full, self.original = self.root / "full", self.root / "original.json"
        self.tried = self.root / "tried.json"
        self.rounds_to = None
        self.config = {"limit": 80, "start": 75, "enabled": True}
        self.writes = []
        real_put = plugnap.put

        def put(path, value):
            self.writes.append((path.name, str(value)))
            error = self.refuse(path.name, value)
            if error:
                raise OSError(error, "refused")
            if self.rounds_to and path.name == "charge_control_end_threshold":
                value = self.rounds_to
            if path.name == "charge_types":   # the kernel marks the active one with brackets
                names = path.read_text().replace("[", "").replace("]", "").split()
                value = " ".join(f"[{n}]" if n == value else n for n in names)
            real_put(path, value)
        patcher = mock.patch.object(plugnap, "put", put)
        patcher.start()
        self.addCleanup(patcher.stop)

    def refuse(self, name, value):
        return None

    def battery(self, name="BAT0", **files):
        path = self.sys / "class/power_supply" / name
        path.mkdir(parents=True)
        for key, value in {"type": "Battery", "capacity": 70, "status": "Charging", **files}.items():
            (path / key).write_text(f"{value}\n")
        return path

    def apply(self, plugged=True):
        return plugnap.apply(self.config, plugnap.find_batteries(self.sys), self.full, self.original, self.tried, plugged)

    def value(self, path, name):
        return (path / name).read_text().strip()

    def test_start_and_end_levels(self):
        b = self.battery(charge_control_start_threshold=0, charge_control_end_threshold=100)
        self.assertEqual([], self.apply())
        self.assertEqual(("75", "80"), (self.value(b, "charge_control_start_threshold"), self.value(b, "charge_control_end_threshold")))

    def test_writes_nothing_when_already_right(self):
        self.battery(charge_control_start_threshold=75, charge_control_end_threshold=80)
        self.apply()
        self.assertEqual([], self.writes)

    def test_start_stays_below_end_at_every_step(self):
        self.battery(charge_control_start_threshold=75, charge_control_end_threshold=80)
        self.config.update(limit=60, start=55)
        self.apply()
        self.config.update(limit=95, start=90)
        self.apply()
        self.assertEqual(["start", "end", "end", "start"], [name.split("_")[2] for name, _ in self.writes])

    def test_end_level_only(self):
        b = self.battery(charge_control_end_threshold=100)
        self.assertEqual([], self.apply())
        self.assertEqual("80", self.value(b, "charge_control_end_threshold"))

    def test_msi_start_is_never_written(self):
        (self.sys / "module/msi_ec").mkdir(parents=True)
        self.battery(charge_control_start_threshold=90, charge_control_end_threshold=100)
        self.apply()
        self.assertEqual([("charge_control_end_threshold", "80")], self.writes)

    def test_laptop_with_only_80_and_100(self):
        self.refuse = lambda name, value: None if value in (80, 100) else errno.EINVAL
        b = self.battery(charge_control_end_threshold=100)
        self.config.update(limit=95, start=90)
        self.assertEqual([], self.apply())
        self.assertEqual("80", self.value(b, "charge_control_end_threshold"))

    def test_rounded_limit_is_written_once(self):
        b = self.battery(charge_control_end_threshold=100)
        self.rounds_to = 60
        self.assertEqual([], self.apply())
        self.assertEqual([], self.apply())
        self.assertEqual(1, len(self.writes))
        (b / "charge_control_end_threshold").write_text("100")   # another tool changed it
        self.apply()
        self.assertEqual(2, len(self.writes))

    def test_ignored_limit_is_reported_but_written_once(self):
        self.battery(charge_control_end_threshold=100)
        self.rounds_to = 100
        for _ in range(3):
            self.assertIn("did not accept", self.apply()[0])
        self.assertEqual(1, len(self.writes))

    def test_refused_limit_is_reported(self):
        self.refuse = lambda name, value: errno.EIO
        self.battery(charge_control_end_threshold=100)
        self.assertIn("could not be set", self.apply()[0])

    def test_dell_needs_custom_mode(self):
        b = self.battery(charge_control_start_threshold=50, charge_control_end_threshold=100, charge_types="Trickle Fast [Standard] Adaptive Custom")
        self.apply()
        self.assertIn("[Custom]", self.value(b, "charge_types"))
        self.config["enabled"] = False
        self.apply()
        self.assertIn("[Standard]", self.value(b, "charge_types"))

    def test_lenovo_charge_types(self):
        b = self.battery(charge_types="Fast [Standard] Long_Life")
        self.assertEqual([], self.apply())
        self.assertIn("[Long_Life]", self.value(b, "charge_types"))
        self.config["enabled"] = False
        self.apply()
        self.assertIn("[Standard]", self.value(b, "charge_types"))

    @unittest.skipIf(os.name == "nt", "Windows does not allow ':' in folder names")
    def test_lenovo_conservation_mode(self):
        self.battery()
        mode = self.sys / "bus/platform/devices/VPC2004:00/conservation_mode"
        mode.parent.mkdir(parents=True)
        mode.write_text("0\n")
        self.assertEqual([], self.apply())
        self.assertEqual("1", mode.read_text())

    def test_unsupported_laptop_is_never_written(self):
        self.battery()
        self.assertIn("no charge limit", self.apply()[0])
        self.assertEqual([], self.writes)

    def test_mouse_battery_is_ignored(self):
        self.battery("hidpp_battery_0", scope="Device", charge_control_end_threshold=100)
        self.assertEqual([], plugnap.find_batteries(self.sys))

    def test_two_batteries(self):
        both = [self.battery(n, charge_control_end_threshold=100) for n in ("BAT0", "BAT1")]
        self.apply()
        self.assertEqual(["80", "80"], [self.value(b, "charge_control_end_threshold") for b in both])

    def test_full_once_then_back(self):
        b = self.battery(charge_control_end_threshold=80)
        self.full.touch()
        self.apply()
        self.assertEqual("100", self.value(b, "charge_control_end_threshold"))
        (b / "capacity").write_text("100")
        self.apply()
        self.assertEqual("80", self.value(b, "charge_control_end_threshold"))
        self.assertFalse(self.full.exists())

    def test_full_once_ends_when_unplugged(self):
        b = self.battery(charge_control_end_threshold=100)
        self.full.touch()
        self.apply(plugged=False)
        self.assertEqual("80", self.value(b, "charge_control_end_threshold"))

    def test_removing_puts_the_first_settings_back(self):
        b = self.battery(charge_control_start_threshold=40, charge_control_end_threshold=90)
        self.apply()
        self.config.update(limit=60, start=55)
        self.apply()
        saved = json.loads(self.original.read_text())
        plugnap.find_batteries(self.sys)[0].restore(saved["BAT0"])
        self.assertEqual(("40", "90"), (self.value(b, "charge_control_start_threshold"), self.value(b, "charge_control_end_threshold")))

    def test_damaged_settings_fall_back(self):
        path = self.root / "config.json"
        for text in ("", "[]", "{broken", '{"limit": 5}', '{"limit": "80"}', '{"limit": 80, "start": 79}', '{"enabled": "no"}'):
            path.write_text(text)
            self.assertEqual(plugnap.DEFAULTS, plugnap.load_config(path), text)

    def test_health_and_text(self):
        self.battery(charge_control_end_threshold=80, energy_full=60445000, energy_full_design=70070000, cycle_count=123)
        b = plugnap.find_batteries(self.sys)[0]
        self.assertEqual((86, 123), (b.health, b.cycles))
        self.assertEqual("Charging. Stops at 80%.", plugnap.describe(b, True, False))
        (b.path / "capacity").write_text("83")
        self.assertIn("Unplug", plugnap.describe(b, True, False))
        (b.path / "status").write_text("Not charging")
        self.assertEqual("Not charging. The limit is reached.", plugnap.describe(b, True, False))

    def test_conflicts(self):
        tlp = self.root / "tlp.conf"
        tlp.write_text("#STOP_CHARGE_THRESH_BAT0=80\n")
        answer = mock.Mock(return_value=mock.Mock(returncode=0, stdout="b false\n"))
        self.assertEqual([], plugnap.conflicts([tlp], answer))
        tlp.write_text("STOP_CHARGE_THRESH_BAT0=80\n")
        answer.return_value.stdout = "b true\n"
        self.assertEqual(2, len(plugnap.conflicts([tlp], answer)))


if __name__ == "__main__":
    unittest.main()
