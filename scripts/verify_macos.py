"""Verify metadata in the actual final ZIP, not just the loose build directory."""
import hashlib, json, plistlib, subprocess, sys, tempfile
from pathlib import Path
archive = Path(sys.argv[1]).resolve()
version = Path("VERSION").read_text().strip()
with tempfile.TemporaryDirectory() as temporary:
    subprocess.run(["ditto", "-x", "-k", str(archive), temporary], check=True)
    apps = list(Path(temporary).glob("*.app"))
    assert len(apps) == 1, "Expected one app"
    app = apps[0]
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    assert info["CFBundleIdentifier"] == "com.mbf.amazoncarouselupdater"
    assert info["CFBundleShortVersionString"] == info["CFBundleVersion"] == version
    binary = app / "Contents/MacOS" / info["CFBundleExecutable"]
    assert set(subprocess.check_output(["lipo", "-archs", str(binary)], text=True).split()) == {"arm64", "x86_64"}
    assert json.loads((binary.parent / "app-version.json").read_text()) == {"appId": "amazon-carousel-updater", "version": version}
    subprocess.run(["codesign", "--verify", "--deep", "--strict", str(app)], check=True)
    record = dict(version=version, os="macos", arch="universal", format="zip", filename=archive.name,
                  sha256=hashlib.sha256(archive.read_bytes()).hexdigest(),
                  installed=dict(packageId=info["CFBundleIdentifier"], name=info["CFBundleDisplayName"], version=version,
                                 portablePath=app.name + "/Contents/MacOS/app-version.json"))
Path(".build").mkdir(exist_ok=True)
Path(".build/package-metadata-macos.json").write_text(json.dumps(record, indent=2) + "\n")
print("MAC PACKAGE METADATA PASS", version, record["installed"])
