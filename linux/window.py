"""The PlugNap window for Linux. It only reads; changes go through "pkexec plugnap", which asks for the password."""
import sys
from pathlib import Path

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gio, GLib, Gtk  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parent))
import plugnap  # noqa: E402

COMMAND = ["pkexec", "/usr/bin/plugnap"]


class Window(Adw.ApplicationWindow):
    def __init__(self, app, sys_root=Path("/sys")):
        super().__init__(application=app, title="PlugNap", default_width=420, resizable=False)
        self.sys_root = sys_root
        self.busy = self.updating = False

        self.percent = Gtk.Label(css_classes=["title-1"])
        self.state = Gtk.Label(wrap=True, justify=Gtk.Justification.CENTER)
        self.bar = Gtk.LevelBar(min_value=0, max_value=100)
        for name in "low", "high", "full":
            self.bar.remove_offset_value(name)

        self.switch = Gtk.Switch(valign=Gtk.Align.CENTER)
        self.switch.connect("notify::active", self.on_switch)
        limit_row = Adw.ActionRow(title="Limit", subtitle="Stops charging so the battery can rest")
        limit_row.add_suffix(self.switch)
        limit_row.set_activatable_widget(self.switch)

        self.scale = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, 50, 100, 1)
        self.scale.set_hexpand(True)
        self.scale.set_draw_value(True)
        self.scale.set_format_value_func(lambda _scale, value: f"{value:.0f}%")
        for mark in 60, 80, 95:
            self.scale.add_mark(mark, Gtk.PositionType.BOTTOM, f"{mark}%")
        self.scale.connect("value-changed", self.on_scale)
        self.save = Gtk.Button(label="Set", valign=Gtk.Align.CENTER, css_classes=["suggested-action"])
        self.save.connect("clicked", lambda _button: self.change("set", str(int(self.scale.get_value()))))
        levels = Gtk.Box(spacing=12, margin_top=8, margin_bottom=8, margin_start=12, margin_end=12)
        levels.append(self.scale)
        levels.append(self.save)
        self.level_row = Adw.PreferencesRow(title="Stop charging at", activatable=False, child=levels)

        self.health, self.cycles = Gtk.Label(), Gtk.Label()
        health_row, cycle_row = Adw.ActionRow(title="Battery health"), Adw.ActionRow(title="Charge cycles")
        health_row.add_suffix(self.health)
        cycle_row.add_suffix(self.cycles)

        self.controls = Adw.PreferencesGroup()
        self.controls.add(limit_row)
        self.controls.add(self.level_row)
        facts = Adw.PreferencesGroup()
        facts.add(health_row)
        facts.add(cycle_row)

        self.full = Gtk.Button(label="Charge to 100% once", css_classes=["pill"], halign=Gtk.Align.CENTER)
        self.full.connect("clicked", lambda _button: self.change("full-once"))
        self.note = Gtk.Label(wrap=True, visible=False, css_classes=["warning"], justify=Gtk.Justification.CENTER)

        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=18, margin_top=12, margin_bottom=24, margin_start=18, margin_end=18)
        for widget in self.percent, self.state, self.bar, self.controls, facts, self.full, self.note:
            box.append(widget)
        page = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        page.append(Adw.HeaderBar(css_classes=["flat"]))
        page.append(box)
        self.set_content(page)

        self.warnings = plugnap.conflicts() if sys_root == Path("/sys") else []
        self.error = ""
        self.refresh(True)
        self.timer = GLib.timeout_add_seconds(5, self.refresh)
        self.connect("close-request", self.on_close)

    def on_close(self, _window):
        GLib.source_remove(self.timer)
        return False

    def refresh(self, levels=False):
        batteries = plugnap.find_batteries(self.sys_root)
        b = batteries[0] if batteries else None
        self.updating = True
        if b is None:
            self.percent.set_label("--")
            self.state.set_label("No battery found.")
        else:
            config = plugnap.load_config()
            full_once = plugnap.FULL_ONCE.exists()
            self.percent.set_label(f"{b.percent}%" if b.percent is not None else "--")
            self.state.set_label(plugnap.describe(b, plugnap.on_charger(self.sys_root), full_once))
            self.bar.set_value(b.percent or 0)
            self.health.set_label(f"{b.health}%" if b.health is not None else "Not available")
            self.cycles.set_label(str(b.cycles or "Not available"))
            self.level_row.set_visible(b.kind == "levels")
            if not self.busy:
                self.switch.set_active(b.limit() is not None or (full_once and config["enabled"]))
            if levels:
                self.scale.set_value(b.limit() if isinstance(b.limit(), int) else config["limit"])
                self.save.set_sensitive(False)
            self.full.set_visible(b.limit() is not None and not full_once)
        self.controls.set_visible(b is not None and b.kind is not None)
        self.controls.set_sensitive(not self.busy)
        self.full.set_sensitive(not self.busy)
        text = "\n".join([self.error] * bool(self.error) + self.warnings)
        self.note.set_label(text)
        self.note.set_visible(bool(text))
        self.updating = False
        return GLib.SOURCE_CONTINUE

    def on_switch(self, switch, _property):
        if not self.updating:
            self.change("on" if switch.get_active() else "off")

    def on_scale(self, _scale):
        if not self.updating:
            self.save.set_sensitive(True)

    def change(self, *arguments):
        self.busy, self.error = True, ""
        try:
            process = Gio.Subprocess.new([*COMMAND, *arguments], Gio.SubprocessFlags.STDOUT_SILENCE | Gio.SubprocessFlags.STDERR_PIPE)
            process.communicate_utf8_async(None, None, self.on_changed)
        except GLib.Error as error:
            self.busy, self.error = False, error.message
        self.refresh()

    def on_changed(self, process, result):
        _ok, _out, errors = process.communicate_utf8_finish(result)
        # 126 means the password window was closed: nothing changed and nothing to report.
        code = process.get_exit_status() if process.get_if_exited() else 1
        self.error = "" if code in (0, 126) else ((errors or "").strip() or "The change did not work.")
        self.busy = False
        self.refresh(True)


class App(Adw.Application):
    def __init__(self):
        super().__init__(application_id="io.github.mnasirayub.PlugNap")

    def do_activate(self):
        (self.get_active_window() or Window(self)).present()


if __name__ == "__main__":
    sys.exit(App().run())
