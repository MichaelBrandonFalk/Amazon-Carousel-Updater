"""Check both the final DEB control metadata and the installed executable/sidecar."""
import hashlib, json, shutil, struct, subprocess, sys
from pathlib import Path
archive = Path(sys.argv[1]).resolve()
version = Path("VERSION").read_text().strip() if Path("VERSION").exists() else sys.argv[2]
def command(*args):
    return subprocess.check_output(args, text=True).strip()
assert command("dpkg-deb", "-f", str(archive), "Package") == "amazon-carousel-updater"
assert command("dpkg-deb", "-f", str(archive), "Version") == version
assert command("dpkg-deb", "-f", str(archive), "Architecture") == "amd64"
assert command("dpkg-query", "-W", "-f=$" + "{Version}", "amazon-carousel-updater") == version
binary = Path(shutil.which("amazon-carousel-updater")).resolve()
with binary.open("rb") as f:
    head = f.read(20)
assert head[:4] == b"\x7fELF" and head[4] == 2 and head[5] == 1 and struct.unpack("<H", head[18:20])[0] == 62
assert json.loads((binary.parent / "app-version.json").read_text()) == {"appId": "amazon-carousel-updater", "version": version}
desktop_files = [Path(p) for p in command("dpkg-query", "-L", "amazon-carousel-updater").splitlines() if p.endswith(".desktop")]
assert len(desktop_files) == 1
desktop_name = next(line.split("=", 1)[1] for line in desktop_files[0].read_text().splitlines() if line.startswith("Name="))
assert desktop_name == "Amazon Carousel Updater"
record = dict(version=version, os="linux", arch="x64", format="deb", filename=archive.name,
              sha256=hashlib.sha256(archive.read_bytes()).hexdigest(),
              installed=dict(packageId="amazon-carousel-updater", name=desktop_name, version=version,
                             executable=str(binary), portablePath=str(binary.parent / "app-version.json")))
Path(".build").mkdir(exist_ok=True)
Path(".build/package-metadata-linux.json").write_text(json.dumps(record, indent=2) + "\n")
print("LINUX PACKAGE METADATA PASS", version, record["installed"])
