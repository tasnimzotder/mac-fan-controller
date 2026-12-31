#!/usr/bin/env python3
import pathlib
import plistlib
import subprocess
import os
import tempfile

app = pathlib.Path("dist/Mac Fan Controller.app")
info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
assert info["LSMinimumSystemVersion"] == "15.0"
engine = app / "Contents/MacOS/mfc-helper"
symbols = subprocess.check_output(["nm", str(engine)], text=True).splitlines()
assert any(line.endswith(" T _mfc_session") for line in symbols), "Blood session missing"
load = subprocess.check_output(["otool", "-l", str(engine)], text=True)
assert "minos 15.0" in load, "Unexpected helper deployment target"
assert info["LSUIElement"] is True, "Dock icon must be hidden"
assert info["CFBundleShortVersionString"] == pathlib.Path("VERSION").read_text().strip()
helper = plistlib.loads((app / "Contents/Library/LaunchDaemons/com.tasnimzotder.mac-fan-controller.helper.plist").read_bytes())
assert helper["BundleProgram"] == "Contents/MacOS/mfc-helper"
assert helper["KeepAlive"] is True
assert helper["MachServices"][helper["Label"]] is True
for executable in [info["CFBundleExecutable"], "mfc-helper"]:
    path = app / "Contents/MacOS" / executable
    assert path.is_file()
    subprocess.run(["codesign", "--verify", "--strict", str(path)], check=True)
subprocess.run(["codesign", "--verify", "--deep", "--strict", str(app)], check=True)
print("Bundle verified: accessory app, launch daemon, versions, peer signatures")

ui = app / "Contents/MacOS" / info["CFBundleExecutable"]
symbols = subprocess.check_output(["nm", str(ui)], text=True).splitlines()
assert any(line.endswith(" T _mfc_ui_render") for line in symbols), "Blood UI missing"
with tempfile.TemporaryDirectory() as data:
    subprocess.run([str(ui), "--demo", "--check-menu"], check=True,
                   env={**os.environ, "MFC_DATA_DIR": data}, timeout=30)
