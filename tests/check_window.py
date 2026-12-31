"""Opens the Linux window on a made-up battery and saves a picture. Needs a display: xvfb-run python3 tests/check_window.py out.png"""
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent.parent / "linux"))
import window  # noqa: E402
from window import Adw, GLib, Gtk  # noqa: E402

folder = tempfile.TemporaryDirectory()
root = Path(folder.name)
files = {"BAT0/type": "Battery", "BAT0/capacity": 80, "BAT0/status": "Not charging", "BAT0/charge_control_end_threshold": 80,
         "BAT0/charge_control_start_threshold": 75, "BAT0/energy_full": 60445000, "BAT0/energy_full_design": 70070000, "BAT0/cycle_count": 123,
         "AC/type": "Mains", "AC/online": 1}
for name, value in files.items():
    path = root / "class/power_supply" / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(f"{value}\n")

app = Adw.Application(application_id="io.github.mnasirayub.PlugNap.Check")
done = []


def picture(win):
    assert win.state.get_label() == "Not charging. The limit is reached.", win.state.get_label()
    assert win.switch.get_active() and win.scale.get_value() == 80 and win.health.get_label() == "86%"
    # Older GTK packages for Python crash while saving pictures (Ubuntu 22.04), so only the window is checked there.
    if Gtk.get_minor_version() >= 10:
        snapshot = Gtk.Snapshot()
        Gtk.WidgetPaintable.new(win).snapshot(snapshot, win.get_width(), win.get_height())
        win.get_renderer().render_texture(snapshot.to_node(), None).save_to_png(sys.argv[1])
    done.append(True)
    app.quit()


def activate(_app):
    win = window.Window(app, root)
    win.present()
    GLib.timeout_add(1500, picture, win)
    GLib.timeout_add_seconds(20, app.quit)


app.connect("activate", activate)
app.run([])
sys.exit(0 if done else 1)
