#!/usr/bin/env python3
"""Overlay Fgram modules and patches onto a clean Telegram-iOS release-13.5 checkout."""

from __future__ import annotations

import argparse
import shutil
import subprocess
import sys
from pathlib import Path

from sdk_compat import apply_xcode26_compat


def run(cmd: list[str], cwd: Path) -> None:
    print("+", " ".join(cmd))
    subprocess.check_call(cmd, cwd=str(cwd))


def main() -> int:
    parser = argparse.ArgumentParser(description="Apply Fgram overlay to Telegram-iOS")
    parser.add_argument("--repo-root", required=True, help="Path to Fgram repository")
    parser.add_argument("--upstream", required=True, help="Path to Telegram-iOS checkout")
    args = parser.parse_args()

    repo_root = Path(args.repo_root).resolve()
    upstream = Path(args.upstream).resolve()

    fgram_src = repo_root / "Fgram"
    fgram_dst = upstream / "submodules" / "Fgram"
    if fgram_dst.exists():
        shutil.rmtree(fgram_dst)
    shutil.copytree(fgram_src, fgram_dst)
    print(f"Copied Fgram module -> {fgram_dst}")

    icons_src = repo_root / "Assets" / "Icons" / "Telegram"
    if icons_src.is_dir():
        shutil.copytree(icons_src, upstream / "Telegram", dirs_exist_ok=True)
        print(f"Applied Fgram icon pack -> {upstream / 'Telegram'}")

    patches_dir = repo_root / "Patches"
    if patches_dir.is_dir():
        patches = sorted(patches_dir.glob("*.patch"))
        for patch in patches:
            run(["git", "apply", "--whitespace=nowarn", str(patch)], cwd=upstream)

    apply_xcode26_compat(upstream)

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
