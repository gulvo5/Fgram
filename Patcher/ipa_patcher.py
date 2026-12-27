#!/usr/bin/env python3
"""IPA inspection and patching engine for Fgram.

Supports two primary installation profiles:
- full: Keeps Widgets, ShareExtension, NotificationService, Intents (ESign / Feather / KSign / Scarlet)
- lite: Strips PlugIns/*.appex and Watch/ for free Apple ID limits (AltStore / SideStore / Sideloadly)
"""

from __future__ import annotations

import hashlib
import plistlib
import shutil
import zipfile
from pathlib import Path
from typing import Any

CHUNK_SIZE = 1024 * 1024


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        while chunk := handle.read(CHUNK_SIZE):
            digest.update(chunk)
    return digest.hexdigest()


def inspect_ipa(ipa_path: Path) -> dict[str, Any]:
    if not ipa_path.is_file():
        raise FileNotFoundError(f"IPA not found: {ipa_path}")

    app_dir: str | None = None
    extensions: list[str] = []
    has_watch = False
    plist_info: dict[str, Any] = {}

    with zipfile.ZipFile(ipa_path, "r") as zf:
        for name in zf.namelist():
            parts = name.split("/")
            if len(parts) >= 2 and parts[0] == "Payload" and parts[1].endswith(".app"):
                if app_dir is None:
                    app_dir = parts[1]
                if len(parts) >= 4 and parts[2] == "PlugIns" and parts[3].endswith(".appex"):
                    if parts[3] not in extensions:
                        extensions.append(parts[3])
                if len(parts) >= 3 and parts[2] == "Watch":
                    has_watch = True

        if not app_dir:
            raise ValueError("Invalid IPA: Payload/<App>.app directory not found")

        info_plist_entry = f"Payload/{app_dir}/Info.plist"
        if info_plist_entry in zf.namelist():
            try:
                plist_info = plistlib.loads(zf.read(info_plist_entry))
            except Exception:
                plist_info = {}

    return {
        "path": str(ipa_path),
        "filename": ipa_path.name,
        "sizeBytes": ipa_path.stat().st_size,
        "appDir": app_dir,
        "displayName": plist_info.get("CFBundleDisplayName") or plist_info.get("CFBundleName") or "",
        "bundleId": plist_info.get("CFBundleIdentifier") or "",
        "version": plist_info.get("CFBundleShortVersionString") or "",
        "build": plist_info.get("CFBundleVersion") or "",
        "extensions": sorted(extensions),
        "hasWatch": has_watch,
    }


def _rewrite_plist_bytes(
    raw: bytes,
    new_display_name: str | None,
    old_bundle_id: str | None,
    new_bundle_id: str | None,
    is_main_app: bool,
) -> bytes:
    try:
        plist_data = plistlib.loads(raw)
    except Exception:
        return raw

    changed = False
    if is_main_app and new_display_name:
        plist_data["CFBundleDisplayName"] = new_display_name
        plist_data["CFBundleName"] = new_display_name
        changed = True

    if new_bundle_id and old_bundle_id and new_bundle_id != old_bundle_id:
        curr_id = plist_data.get("CFBundleIdentifier")
        if isinstance(curr_id, str):
            if is_main_app:
                plist_data["CFBundleIdentifier"] = new_bundle_id
                changed = True
            elif curr_id.startswith(old_bundle_id + "."):
                suffix = curr_id[len(old_bundle_id):]
                plist_data["CFBundleIdentifier"] = new_bundle_id + suffix
                changed = True
        companion = plist_data.get("WKCompanionAppBundleIdentifier")
        if isinstance(companion, str) and companion == old_bundle_id:
            plist_data["WKCompanionAppBundleIdentifier"] = new_bundle_id
            changed = True

    if not changed:
        return raw
    return plistlib.dumps(plist_data, fmt=plistlib.FMT_BINARY)


def patch_ipa(
    source_ipa: Path,
    output_ipa: Path,
    profile: str = "lite",
    remove_extensions: list[str] | None = None,
    strip_watch: bool | None = None,
    display_name: str | None = None,
    bundle_id: str | None = None,
) -> dict[str, Any]:
    """Patch an IPA for either Full (paid certs) or Lite (free Apple ID) sideloading."""
    if profile not in ("full", "lite"):
        raise ValueError(f"Unsupported profile: {profile}")

    meta = inspect_ipa(source_ipa)
    app_dir = meta["appDir"]
    old_bundle_id = meta["bundleId"] or None
    new_display_name = (display_name or "").strip() or None
    new_bundle_id = (bundle_id or "").strip() or None

    if profile == "lite":
        extensions_to_remove = set(meta["extensions"])
        should_strip_watch = True
    else:
        extensions_to_remove = set(remove_extensions or [])
        should_strip_watch = bool(strip_watch) if strip_watch is not None else False

    removed_actual: set[str] = set()
    kept_extensions: set[str] = set()

    output_ipa.parent.mkdir(parents=True, exist_ok=True)
    tmp_out = output_ipa.with_suffix(".ipa.tmp")
    if tmp_out.exists():
        tmp_out.unlink()

    main_info_entry = f"Payload/{app_dir}/Info.plist"

    try:
        with zipfile.ZipFile(source_ipa, "r") as zin, zipfile.ZipFile(
            tmp_out, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6
        ) as zout:
            for info in zin.infolist():
                parts = info.filename.split("/")
                if len(parts) >= 3 and parts[0] == "Payload" and parts[1] == app_dir:
                    sub = parts[2]
                    if sub == "PlugIns":
                        # If all extensions are removed, omit PlugIns dir too
                        if len(parts) == 3 and extensions_to_remove == set(meta["extensions"]):
                            continue
                        if len(parts) >= 4 and parts[3].endswith(".appex"):
                            ext_name = parts[3]
                            if ext_name in extensions_to_remove:
                                removed_actual.add(ext_name)
                                continue
                            kept_extensions.add(ext_name)
                    elif sub == "Watch" and should_strip_watch:
                        removed_actual.add("Watch")
                        continue

                new_info = zipfile.ZipInfo(filename=info.filename, date_time=info.date_time)
                new_info.compress_type = zipfile.ZIP_DEFLATED if not info.is_dir() else zipfile.ZIP_STORED
                new_info.external_attr = info.external_attr
                new_info.create_system = info.create_system

                if info.is_dir():
                    zout.writestr(new_info, b"")
                    continue

                is_symlink = ((info.external_attr >> 16) & 0o170000) == 0o120000
                if is_symlink:
                    with zin.open(info, "r") as src:
                        zout.writestr(new_info, src.read())
                    continue

                is_main_plist = info.filename == main_info_entry
                is_ext_plist = (
                    len(parts) == 5
                    and parts[0] == "Payload"
                    and parts[1] == app_dir
                    and parts[2] == "PlugIns"
                    and parts[3].endswith(".appex")
                    and parts[4] == "Info.plist"
                )

                if (is_main_plist or is_ext_plist) and (new_display_name or new_bundle_id):
                    with zin.open(info, "r") as src:
                        raw = src.read()
                    patched = _rewrite_plist_bytes(
                        raw,
                        new_display_name=new_display_name,
                        old_bundle_id=old_bundle_id,
                        new_bundle_id=new_bundle_id,
                        is_main_app=is_main_plist,
                    )
                    zout.writestr(new_info, patched)
                else:
                    with zin.open(info, "r") as src, zout.open(new_info, "w") as dst:
                        shutil.copyfileobj(src, dst, length=CHUNK_SIZE)

        tmp_out.replace(output_ipa)
    except Exception:
        tmp_out.unlink(missing_ok=True)
        raise

    return {
        "outputPath": str(output_ipa),
        "filename": output_ipa.name,
        "profile": profile,
        "sizeBytes": output_ipa.stat().st_size,
        "sha256": sha256_file(output_ipa),
        "removedExtensions": sorted(removed_actual),
        "keptExtensions": sorted(kept_extensions),
        "displayName": new_display_name or meta["displayName"],
        "bundleId": new_bundle_id or meta["bundleId"],
    }
