#!/usr/bin/env python3
"""IPA inspection and patching engine for Fgram.

Supports two primary installation profiles:
- full: Keeps Widgets, ShareExtension, NotificationService, Intents (ESign / Feather / KSign / Scarlet)
- lite: Strips PlugIns/*.appex and Watch/ for free Apple ID limits (AltStore / SideStore / Sideloadly)

Also injects pre-configured fgram_defaults.json, pre-installed JS plugins into
Payload/<App>.app/fgram_plugins/, optional default Fgram icon preset switching,
and custom CFBundleDisplayName / CFBundleIdentifier rewriting.
"""

from __future__ import annotations

import hashlib
import json
import os
import plistlib
import shutil
import zipfile
from pathlib import Path
from typing import Any

CHUNK_SIZE = 1024 * 1024

ICON_PRESET_FILES: dict[str, list[str]] = {
    "black": ["BlackIcon", "BlackNotificationIcon"],
    "white": ["WhiteFilledIcon"],
    "chrome": [
        "New1_60x60",
        "New1_76x76",
        "New1_83.5x83.5",
        "New1_120x120",
        "New1_152x152",
        "New1_167x167",
        "New1_180x180",
    ],
    "obsidian": ["BlackFilledIcon"],
    "ice": [
        "New2_60x60",
        "New2_76x76",
        "New2_83.5x83.5",
        "New2_120x120",
        "New2_152x152",
        "New2_167x167",
        "New2_180x180",
    ],
}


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
    bundled_plugins: list[str] = []
    has_defaults = False
    plist_info: dict[str, Any] = {}

    with zipfile.ZipFile(ipa_path, "r") as zf:
        names = zf.namelist()
        for name in names:
            parts = name.split("/")
            if len(parts) >= 2 and parts[0] == "Payload" and parts[1].endswith(".app"):
                if app_dir is None:
                    app_dir = parts[1]
                if len(parts) >= 4 and parts[2] == "PlugIns" and parts[3].endswith(".appex"):
                    if parts[3] not in extensions:
                        extensions.append(parts[3])
                if len(parts) >= 3 and parts[2] == "Watch":
                    has_watch = True
                if len(parts) == 3 and parts[2] == "fgram_defaults.json":
                    has_defaults = True
                if len(parts) == 4 and parts[2] == "fgram_plugins" and parts[3].endswith(".js"):
                    bundled_plugins.append(parts[3])

        if not app_dir:
            raise ValueError("Invalid IPA: Payload/<App>.app directory not found")

        info_plist_entry = f"Payload/{app_dir}/Info.plist"
        if info_plist_entry in names:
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
        "hasFgramDefaults": has_defaults,
        "bundledPlugins": sorted(bundled_plugins),
    }


def _apply_primary_icon_preset(
    plist_data: dict[str, Any],
    preset: str | None,
    app_files: set[str],
) -> bool:
    if not preset:
        return False
    key = preset.strip().lower()
    if key in ("", "default"):
        return False
    candidates = ICON_PRESET_FILES.get(key)
    if not candidates:
        return False

    # Verify at least one matching icon PNG exists at app bundle root before overriding
    has_loose = any(
        fname.startswith(prefix) and fname.endswith(".png")
        for fname in app_files
        for prefix in candidates
    )
    if not has_loose:
        return False

    for icons_key in ("CFBundleIcons", "CFBundleIcons~ipad"):
        icons_dict = plist_data.get(icons_key)
        if not isinstance(icons_dict, dict):
            icons_dict = {}
        primary = icons_dict.get("CFBundlePrimaryIcon")
        if not isinstance(primary, dict):
            primary = {}
        primary["CFBundleIconFiles"] = list(candidates)
        primary["UIPrerenderedIcon"] = True
        primary.pop("CFBundleIconName", None)
        icons_dict["CFBundlePrimaryIcon"] = primary
        plist_data[icons_key] = icons_dict
    return True


def _rewrite_plist_bytes(
    raw: bytes,
    new_display_name: str | None,
    old_bundle_id: str | None,
    new_bundle_id: str | None,
    is_main_app: bool,
    icon_preset: str | None = None,
    app_files: set[str] | None = None,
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

    if is_main_app and icon_preset and app_files is not None:
        if _apply_primary_icon_preset(plist_data, icon_preset, app_files):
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
    icon_preset: str | None = None,
    fgram_defaults: dict[str, Any] | None = None,
    bundled_plugins: dict[str, bytes] | None = None,
) -> dict[str, Any]:
    """Patch an IPA for Full or Lite sideloading with optional Fgram defaults/plugins."""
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

    inject_defaults_bytes: bytes | None = None
    if fgram_defaults:
        payload_defaults = dict(fgram_defaults)
        payload_defaults.setdefault(
            "seedVersion",
            hashlib.sha256(
                json.dumps(payload_defaults, sort_keys=True, ensure_ascii=False).encode("utf-8")
            ).hexdigest()[:12],
        )
        inject_defaults_bytes = (
            json.dumps(payload_defaults, ensure_ascii=False, indent=2) + "\n"
        ).encode("utf-8")

    inject_plugins: dict[str, bytes] = {}
    if bundled_plugins:
        for fname, content in bundled_plugins.items():
            clean = os.path.basename(fname)
            if clean.endswith(".js") and content:
                inject_plugins[f"Payload/{app_dir}/fgram_plugins/{clean}"] = content

    defaults_entry = f"Payload/{app_dir}/fgram_defaults.json"
    main_info_entry = f"Payload/{app_dir}/Info.plist"

    removed_actual: set[str] = set()
    kept_extensions: set[str] = set()

    output_ipa.parent.mkdir(parents=True, exist_ok=True)
    tmp_out = output_ipa.with_suffix(".ipa.tmp")
    if tmp_out.exists():
        tmp_out.unlink()

    try:
        with zipfile.ZipFile(source_ipa, "r") as zin:
            app_root_files = {
                n.split("/", 2)[2]
                for n in zin.namelist()
                if n.startswith(f"Payload/{app_dir}/") and len(n.split("/")) == 3
            }

            with zipfile.ZipFile(
                tmp_out, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=1
            ) as zout:
                for info in zin.infolist():
                    parts = info.filename.split("/")
                    if len(parts) >= 3 and parts[0] == "Payload" and parts[1] == app_dir:
                        sub = parts[2]
                        if sub == "PlugIns":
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

                    if inject_defaults_bytes is not None and info.filename == defaults_entry:
                        continue
                    if info.filename in inject_plugins:
                        continue

                    new_info = zipfile.ZipInfo(filename=info.filename, date_time=info.date_time)
                    new_info.compress_type = (
                        zipfile.ZIP_DEFLATED if not info.is_dir() else zipfile.ZIP_STORED
                    )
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

                    if (is_main_plist or is_ext_plist) and (
                        new_display_name or new_bundle_id or (is_main_plist and icon_preset)
                    ):
                        with zin.open(info, "r") as src:
                            raw = src.read()
                        patched = _rewrite_plist_bytes(
                            raw,
                            new_display_name=new_display_name,
                            old_bundle_id=old_bundle_id,
                            new_bundle_id=new_bundle_id,
                            is_main_app=is_main_plist,
                            icon_preset=icon_preset,
                            app_files=app_root_files,
                        )
                        zout.writestr(new_info, patched)
                    else:
                        with zin.open(info, "r") as src, zout.open(new_info, "w") as dst:
                            shutil.copyfileobj(src, dst, length=CHUNK_SIZE)

                if inject_defaults_bytes is not None:
                    zout.writestr(defaults_entry, inject_defaults_bytes, compress_type=zipfile.ZIP_DEFLATED)

                for plugin_entry, plugin_bytes in inject_plugins.items():
                    zout.writestr(plugin_entry, plugin_bytes, compress_type=zipfile.ZIP_DEFLATED)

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
        "iconPreset": icon_preset or "default",
        "injectedPlugins": sorted(os.path.basename(k) for k in inject_plugins),
    }
