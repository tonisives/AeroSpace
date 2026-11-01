#!/usr/bin/env python3
"""Certificate-sign local AeroSpace builds with a stable macOS identity."""
import argparse
import os
from pathlib import Path
import plistlib
import re
import subprocess


def signing_identity():
    available = subprocess.check_output(
        ["security", "find-identity", "-v", "-p", "codesigning"], text=True)
    identities = re.findall(r'([A-Fa-f0-9]{40}) "([^"]+)"', available)
    configured = os.environ.get("AEROSPACE_SIGNING_IDENTITY", "").strip() or \
        os.environ.get("APPLE_SIGNING_IDENTITY", "").strip()
    if configured:
        identities = [(digest, name) for digest, name in identities
                      if configured.upper() == digest.upper() or configured == name]
    else:
        identities = [(digest, name) for digest, name in identities
                      if name.startswith("Developer ID Application:")]
    if not identities or len({name for _, name in identities}) != 1:
        raise ValueError("Set AEROSPACE_SIGNING_IDENTITY to a code-signing certificate name or fingerprint")
    # Renewed certificates may have the same name; codesign needs an exact fingerprint.
    return identities[0][0].upper()


def sign(path, identity, identifier):
    requirement = f'identifier "{identifier}" and certificate leaf = H"{identity}"'
    verified = subprocess.run(
        ["codesign", "--verify", "--deep", "--strict", "-R=" + requirement, str(path)],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if verified.returncode:
        subprocess.run(["codesign", "--force", "--options", "runtime", "--timestamp=none",
                        "--identifier", identifier, "--sign", identity, str(path)], check=True)
    subprocess.run(["codesign", "--verify", "--deep", "--strict", "-R=" + requirement,
                    str(path)], check=True)
    details = subprocess.check_output(["codesign", "-d", "-r-", str(path)],
                                      stderr=subprocess.STDOUT, text=True)
    designated = next(line for line in details.splitlines() if "designated =>" in line)
    if "cdhash" in designated:
        raise ValueError(f"Signature still depends on the executable hash: {path}")
    print(designated)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    parser.add_argument("cli", type=Path, nargs="?")
    args = parser.parse_args()
    try:
        info = plistlib.loads((args.app / "Contents/Info.plist").read_bytes())
        if info["CFBundleIdentifier"] != "bobko.aerospace":
            raise ValueError("Expected the bobko.aerospace app bundle")
        identity = signing_identity()
        sign(args.app, identity, info["CFBundleIdentifier"])
        if args.cli:
            sign(args.cli, identity, "aerospace")
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"AeroSpace signing failed: {error}\n")


if __name__ == "__main__":
    main()
