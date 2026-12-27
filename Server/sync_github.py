#!/usr/bin/env python3
"""Optional pull-sync helper for Raspberry Pi behind NAT.

Polls a GitHub repository's latest release for Fgram IPA assets and publishes
them into the local fgram-server via HTTP (keeping only 1 release on disk).
"""

from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
import urllib.request
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent


def load_env(path: Path) -> None:
    if not path.is_file():
        return
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        os.environ.setdefault(k.strip(), v.strip().strip('"').strip("'"))


def gh_get_json(url: str, token: str) -> dict:
    headers = {"User-Agent": "fgram-pi-sync", "Accept": "application/vnd.github+json"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    req = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(req, timeout=30) as resp:
        return json.loads(resp.read().decode("utf-8"))


def download_file(url: str, dest: Path, token: str) -> None:
    headers = {"User-Agent": "fgram-pi-sync", "Accept": "application/octet-stream"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    req = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(req, timeout=600) as resp, dest.open("wb") as out:
        while chunk := resp.read(1024 * 1024):
            out.write(chunk)


def main() -> int:
    load_env(BASE_DIR / ".env")
    repo = os.environ.get("FGRAM_GITHUB_REPO", "").strip()
    if not repo:
        print("FGRAM_GITHUB_REPO not set; skipping sync.")
        return 0
    gh_token = os.environ.get("FGRAM_GITHUB_TOKEN", "").strip()
    upload_key = os.environ.get("FGRAM_UPLOAD_API_KEY", "").strip()
    port = os.environ.get("FGRAM_PORT", "8890")
    local_base = f"http://127.0.0.1:{port}"

    latest = gh_get_json(f"https://api.github.com/repos/{repo}/releases/latest", gh_token)
    tag = latest.get("tag_name", "13.5").lstrip("v")
    build_id = str(latest.get("id", "1"))

    try:
        req = urllib.request.Request(
            f"{local_base}/api/v1/releases/latest",
            headers={"X-API-Key": upload_key},
        )
        with urllib.request.urlopen(req, timeout=10) as resp:
            curr = json.loads(resp.read().decode("utf-8"))
            if curr.get("version") == tag and str(curr.get("build")) == build_id:
                print(f"Already up to date: {tag} build {build_id}")
                return 0
    except Exception:
        pass

    assets = latest.get("assets", [])
    full_asset = next((a for a in assets if a["name"].lower().endswith("-full.ipa") or a["name"].lower() == "fgram.ipa"), None)
    if not full_asset:
        print("No Full IPA asset found in latest GitHub release.")
        return 0

    with tempfile.TemporaryDirectory() as tmp:
        ipa_file = Path(tmp) / full_asset["name"]
        download_file(full_asset["url"], ipa_file, gh_token)
        subprocess.run(
            [
                sys.executable,
                str(BASE_DIR / "push_release.py"),
                "--server",
                local_base,
                "--key",
                upload_key,
                "--ipa",
                str(ipa_file),
                "--version",
                tag,
                "--build",
                build_id,
                "--variant",
                "full",
                "--changelog",
                (latest.get("body") or f"Release {tag}")[:500],
            ],
            check=True,
        )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
