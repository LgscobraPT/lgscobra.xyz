#!/usr/bin/env python3
"""Builds the add-on and puts it where servers fetch it from (docs/addon/).

Needs the .NET 9 SDK, or Docker with --docker. Raise <Version> in the project
file and describe the change in CHANGES below first; earlier versions stay in
the list. GitHub Pages serves docs/ from the main branch, so servers see a new
version once it is merged.
"""
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
import zipfile
from datetime import datetime, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent
OUT = HERE.parent / "docs" / "addon"
SITE = os.environ.get("ADDON_SITE", "https://lgscobrapt.github.io/lgscobra.xyz/addon")

# The server version it is built against is the oldest one it runs on.
CHANGES = (
    "Richer profile pages. A title that was only opened no longer counts: it takes 5 minutes of watching, "
    "or a tenth of something shorter."
)


def main():
    project = (HERE / "Lgscobra.People.csproj").read_text()
    version = re.search(r"<Version>([\d.]+)</Version>", project)[1]
    server = re.search(r">([\d.]+)</JellyfinVersion>", project)[1]
    with tempfile.TemporaryDirectory() as folder:
        # The build may run as root in Docker: keep what it leaves out of the source.
        if "--docker" in sys.argv:
            subprocess.run(docker(folder), check=True)
        else:
            subprocess.run(build(HERE, folder), check=True)
        library = (Path(folder) / "Lgscobra.People.dll").read_bytes()

    OUT.mkdir(parents=True, exist_ok=True)
    archive = OUT / f"lgscobra-people-{version}.zip"
    with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as file:
        # A fixed date, so that the same source gives the same file.
        file.writestr(zipfile.ZipInfo("Lgscobra.People.dll", (2026, 1, 1, 0, 0, 0)), library, zipfile.ZIP_DEFLATED)

    listed = OUT / "manifest.json"
    addon = json.loads(listed.read_text())[0] if listed.exists() else {"versions": []}
    entry = {
        "version": version,
        "changelog": CHANGES,
        "targetAbi": f"{server}.0",
        "sourceUrl": f"{SITE}/{archive.name}",
        "checksum": hashlib.md5(archive.read_bytes()).hexdigest(),
        "timestamp": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    }
    addon = {
        "guid": "5a0c6f0e-6f0b-4f5e-9d0a-7f3c1b1f6c21",
        "name": "lgscobra.xyz People",
        "description": "Lets the accounts of this server see each other's public profile and what they are "
        "watching in the lgscobra.xyz app. Your library, accounts and history stay as they are. "
        "Everyone can turn their own profile off in the app.",
        "overview": "Public profiles for the lgscobra.xyz app.",
        "owner": "LgscobraPT",
        "category": "General",
        "versions": [entry] + [old for old in addon["versions"] if old["version"] != version],
    }
    listed.write_text(json.dumps([addon], indent=2, ensure_ascii=False) + "\n")
    print(f"{archive.name}: {archive.stat().st_size} bytes, md5 {entry['checksum']}")


def build(source, out):
    return ["dotnet", "build", str(source / "Lgscobra.People.csproj"), "-c", "Release", "-o", str(out)]


def docker(out):
    """Passes the proxy on where there is one."""
    command = ["docker", "run", "--rm", "--network", "host", "-v", f"{HERE}:/src", "-v", f"{out}:/out"]
    for name in ("HTTPS_PROXY", "HTTP_PROXY", "NO_PROXY"):
        if name in os.environ:
            command += ["-e", name]
    if bundle := os.environ.get("ADDON_CA_BUNDLE"):
        command += ["-v", f"{bundle}:/ca.crt:ro", "-e", "SSL_CERT_FILE=/ca.crt"]
    return command + ["mcr.microsoft.com/dotnet/sdk:9.0"] + build(Path("/src"), "/out")


if __name__ == "__main__":
    main()
