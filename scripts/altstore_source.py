#!/usr/bin/env python3
"""Build the sideloading feed from the actual packaged app, never from guessed metadata."""
import argparse
import datetime
import hashlib
import json
from pathlib import Path
import plistlib
import re
import zipfile


def make_source(ipa, repo, tag, previous=None):
    if not re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+", repo):
        raise ValueError("Invalid repository")
    if not re.fullmatch(r"(?:ios-)?v\d+\.\d+\.\d+(?:[-.][A-Za-z0-9.-]+)?", tag):
        raise ValueError("Invalid release tag")
    with zipfile.ZipFile(ipa) as archive:
        info = plistlib.loads(archive.read("Payload/Runner.app/Info.plist"))
    identifier = info["CFBundleIdentifier"]
    if identifier != "net.aerya.scrobr":
        raise ValueError("Unexpected bundle identifier")
    version = {
        "version": info["CFBundleShortVersionString"],
        "buildVersion": info["CFBundleVersion"],
        "date": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "downloadURL": f"https://github.com/{repo}/releases/download/{tag}/Scrobr.ipa",
        "localizedDescription": f"Scrobr iOS {tag}. Sources AGPL-3.0 incluses dans la release.",
        "size": ipa.stat().st_size,
        "minOSVersion": info["MinimumOSVersion"],
        "sha256": hashlib.sha256(ipa.read_bytes()).hexdigest(),
    }
    versions = []
    if previous:
        for app in previous.get("apps", []):
            if app.get("bundleIdentifier") == identifier:
                versions = app.get("versions", [])
    versions = [v for v in versions if v["downloadURL"] != version["downloadURL"]]
    versions.append(version)
    versions.sort(key=lambda v: (tuple(map(int, v["version"].split("."))), int(v.get("buildVersion", 0))), reverse=True)
    icon = f"https://raw.githubusercontent.com/{repo}/main/ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png"
    return {
        "name": "Scrobr iOS", "identifier": "net.aerya.scrobr.source",
        "sourceURL": f"https://raw.githubusercontent.com/{repo}/altstore/altstore.json",
        "subtitle": "Client Scrob par driftywinds, portage iOS par Aerya",
        "website": f"https://github.com/{repo}", "iconURL": icon,
        "apps": [{
            "name": "Scrobr", "bundleIdentifier": identifier,
            "developerName": "driftywinds / Aerya (iOS)",
            "localizedDescription": "Client pour votre serveur Scrob. Licence AGPL-3.0. Installation avec AltStore Classic, SideStore ou Sideloadly ; signature avec votre identifiant Apple.",
            "iconURL": icon, "tintColor": "5C4EE7", "versions": versions[:20],
            "appPermissions": {
                "entitlements": [],
                "privacy": [{"name": key, "usageDescription": value}
                            for key, value in info.items()
                            if key.startswith("NS") and key.endswith("UsageDescription")],
            },
        }], "news": [],
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("ipa", type=Path)
    parser.add_argument("--repo", required=True)
    parser.add_argument("--tag", required=True)
    parser.add_argument("--previous", type=Path)
    parser.add_argument("--output", type=Path, default=Path("altstore.json"))
    args = parser.parse_args()
    previous = json.loads(args.previous.read_text()) if args.previous and args.previous.exists() else None
    args.output.write_text(json.dumps(make_source(args.ipa, args.repo, args.tag, previous), ensure_ascii=False, indent=2) + "\n")
