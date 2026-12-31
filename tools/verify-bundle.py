#!/usr/bin/env python3
import json
import os
import pathlib
import plistlib
import sqlite3
import subprocess
import tempfile

app = pathlib.Path("dist/Mac Fan Controller.app")
info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
assert info["LSMinimumSystemVersion"] == "15.0"
engine = app / "Contents/MacOS/mfc-helper"
symbols = subprocess.check_output(["nm", str(engine)], text=True).splitlines()
assert any(line.endswith(" T _mfc_drive") for line in symbols), "Blood session missing"
load = subprocess.check_output(["otool", "-l", str(engine)], text=True)
assert "minos 15.0" in load, "Unexpected helper deployment target"
assert info["LSUIElement"] is True, "Dock icon must be hidden"
assert info["CFBundleShortVersionString"] == pathlib.Path("VERSION").read_text().strip()
helper = plistlib.loads(
    (
        app
        / "Contents/Library/LaunchDaemons/com.tasnimzotder.mac-fan-controller.helper.plist"
    ).read_bytes()
)
assert helper["BundleProgram"] == "Contents/MacOS/mfc-helper"
assert helper["KeepAlive"] is True
assert helper["MachServices"][helper["Label"]] is True
for executable in [info["CFBundleExecutable"], "mfc-helper"]:
    path = app / "Contents/MacOS" / executable
    assert path.is_file()
    libraries = subprocess.check_output(["otool", "-L", str(path)], text=True)
    assert "libswift" not in libraries.lower(), "Unexpected Swift dependency"
    subprocess.run(["codesign", "--verify", "--strict", str(path)], check=True)
subprocess.run(["codesign", "--verify", "--deep", "--strict", str(app)], check=True)
print("Bundle verified: accessory app, launch daemon, versions, peer signatures")

ui = app / "Contents/MacOS" / info["CFBundleExecutable"]
symbols = subprocess.check_output(["nm", str(ui)], text=True).splitlines()
assert any(line.endswith(" T _mfc_ui_render") for line in symbols), "Blood UI missing"
with tempfile.TemporaryDirectory() as data:
    subprocess.run(
        [str(ui), "--demo", "--check-menu"],
        check=True,
        env={**os.environ, "MFC_DATA_DIR": data},
        timeout=30,
    )
    folder = pathlib.Path(data)
    assert not (folder / "fan-controller.sqlite3").exists()
    with sqlite3.connect(folder / "demo.sqlite3") as db:
        settings = json.loads(db.execute("SELECT json FROM settings").fetchone()[0])
        assert "mode" not in settings
        assert settings["historyDays"] == 1
        assert settings["manualFractions"][:2] == [0.7, 0.7]
        assert db.execute("SELECT temperature, rpm FROM samples").fetchone() == (
            64,
            3020,
        )
    for screen in ("performance", "manual", "history", "monitor", "settings"):
        assert (folder / f"{screen}.png").stat().st_size > 1000
