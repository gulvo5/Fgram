#!/usr/bin/env python3
"""Package Fgram-Full.ipa (all extensions) and Fgram-Lite.ipa (no PlugIns/Watch)."""

from __future__ import annotations

import argparse
import shutil
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO_ROOT / "Patcher"))

from ipa_patcher import patch_ipa  # noqa: E402


def main() -> int:
    parser = argparse.ArgumentParser(description="Generate Full and Lite IPA variants")
    parser.add_argument("--input-ipa", required=True, help="Built Telegram.ipa from Bazel")
    parser.add_argument("--out-dir", required=True, help="Directory for output IPAs")
    parser.add_argument("--version", default="13.5", help="Fgram version")
    args = parser.parse_args()

    src = Path(args.input_ipa).resolve()
    out_dir = Path(args.out_dir).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)

    full_out = out_dir / f"Fgram-{args.version}-Full.ipa"
    lite_out = out_dir / f"Fgram-{args.version}-Lite.ipa"

    shutil.copy2(src, full_out)
    res_lite = patch_ipa(source_ipa=src, output_ipa=lite_out, profile="lite")

    print(f"Full IPA: {full_out} ({full_out.stat().st_size} bytes)")
    print(f"Lite IPA: {lite_out} ({res_lite['sizeBytes']} bytes, removed: {res_lite['removedExtensions']})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
