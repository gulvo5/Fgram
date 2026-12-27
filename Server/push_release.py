#!/usr/bin/env python3
"""Upload a built Fgram IPA to the Raspberry Pi update server."""

from __future__ import annotations

import argparse
import os
import sys
import urllib.parse
import urllib.request
from pathlib import Path


def main() -> int:
    parser = argparse.ArgumentParser(description="Push Fgram IPA release to fgram-server")
    parser.add_argument("--server", required=True, help="Server base URL, e.g. http://192.168.1.159:8890")
    parser.add_argument("--key", required=True, help="FGRAM_UPLOAD_API_KEY")
    parser.add_argument("--ipa", required=True, help="Path to .ipa file")
    parser.add_argument("--version", default="13.5", help="Fgram version")
    parser.add_argument("--build", required=True, help="Build number")
    parser.add_argument("--variant", choices=["full", "lite"], default="full")
    parser.add_argument("--changelog", default="", help="Release changelog text")
    args = parser.parse_args()

    ipa_path = Path(args.ipa)
    if not ipa_path.is_file():
        sys.stderr.write(f"IPA not found: {ipa_path}\n")
        return 1

    params = urllib.parse.urlencode(
        {
            "version": args.version,
            "build": args.build,
            "variant": args.variant,
            "changelog": args.changelog,
        }
    )
    url = f"{args.server.rstrip('/')}/api/v1/releases/upload?{params}"
    size = ipa_path.stat().st_size

    with ipa_path.open("rb") as data_stream:
        req = urllib.request.Request(
            url,
            data=data_stream,
            method="POST",
            headers={
                "X-API-Key": args.key,
                "Content-Type": "application/octet-stream",
                "Content-Length": str(size),
            },
        )
        with urllib.request.urlopen(req, timeout=600) as resp:
            body = resp.read().decode("utf-8")
            print(body)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
