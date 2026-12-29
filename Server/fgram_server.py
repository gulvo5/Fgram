#!/usr/bin/env python3
"""Fgram release, PWA mobile patcher, and plugin update server for Raspberry Pi.

Features:
- Streaming upload & download (bounded memory for 1 GB RAM devices)
- On-the-fly custom IPA patching (/api/v1/patch-ipa) right on iPhone or PC
- Automatic Full -> Lite (.ipa without PlugIns/ and Watch/) packaging
- Strict retention policy (KEEP_RELEASES=1): deletes old releases on promotion
- Optional automatic GitHub Release sync (/api/v1/sync-github + background poller)
- Optional remote macOS CI dispatch (/api/v1/trigger-build) when FGRAM_GITHUB_TOKEN set
- Monochrome B&W iPhone PWA Web Patcher UI on /
"""

from __future__ import annotations

import hmac
import hashlib
import http.server
import json
import os
import plistlib
import posixpath
import re
import shutil
import socketserver
import subprocess
import sys
import tarfile
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import zipfile
from datetime import datetime, timezone
from pathlib import Path
from typing import Any


def load_env_file(env_path: Path) -> None:
    if not env_path.is_file():
        return
    for raw_line in env_path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        key = key.strip()
        value = value.strip().strip('"').strip("'")
        os.environ.setdefault(key, value)


BASE_DIR = Path(__file__).resolve().parent
load_env_file(BASE_DIR / ".env")

# Locate shared ipa_patcher module (either adjacent when deployed to Pi or ../Patcher in repo)
if (BASE_DIR / "ipa_patcher.py").is_file():
    sys.path.insert(0, str(BASE_DIR))
elif (BASE_DIR.parent / "Patcher" / "ipa_patcher.py").is_file():
    sys.path.insert(0, str(BASE_DIR.parent / "Patcher"))

from ipa_patcher import patch_ipa  # noqa: E402

HOST = os.environ.get("FGRAM_HOST", "0.0.0.0")
PORT = int(os.environ.get("FGRAM_PORT", "8890"))
DATA_DIR = Path(os.environ.get("FGRAM_DATA_DIR", str(BASE_DIR / "storage")))
WEB_DIR = Path(os.environ.get("FGRAM_WEB_DIR", str(BASE_DIR / "web")))
CLIENT_API_KEY = os.environ.get("FGRAM_CLIENT_API_KEY", "")
UPLOAD_API_KEY = os.environ.get("FGRAM_UPLOAD_API_KEY", "")
GITHUB_REPO = os.environ.get("FGRAM_GITHUB_REPO", "gulvo5/Fgram").strip()
GITHUB_TOKEN = os.environ.get("FGRAM_GITHUB_TOKEN", "").strip()
KEEP_RELEASES = max(1, int(os.environ.get("FGRAM_KEEP_RELEASES", "1")))
AUTO_SYNC_MINUTES = max(5, int(os.environ.get("FGRAM_AUTO_SYNC_MINUTES", "15")))

RELEASES_DIR = DATA_DIR / "releases"
STAGING_DIR = DATA_DIR / "staging"
CATALOG_DIR = DATA_DIR / "catalog"
SOURCES_DIR = DATA_DIR / "sources"
PATCHER_DIR = DATA_DIR / "patcher"
MANIFEST_PATH = RELEASES_DIR / "latest.json"
SOURCES_META_PATH = SOURCES_DIR / "meta.json"
PATCHER_META_PATH = PATCHER_DIR / "latest.json"

UPLOAD_LOCK = threading.Lock()
SYNC_LOCK = threading.Lock()
CHUNK_SIZE = 1024 * 1024  # 1 MiB streaming chunks

LAST_SYNC_STATUS: dict[str, Any] = {
    "running": False,
    "lastSyncAt": None,
    "lastResult": None,
    "lastError": None,
}

# Minimal 192x192 monochrome Fgram swallow PNG fallback / SVG served natively
SWALLOW_SVG = """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">
  <rect width="1024" height="1024" rx="224" fill="#141416"/>
  <path fill="#FFFFFF" d="M236 218c138 30 278 96 364 176 48 45 78 90 92 132 54-18 112-8 158 26l48 22-46 20c-44 20-76 52-104 102-64 114-142 204-262 284 44-86 80-176 92-270-70 28-174 96-314 196 58-80 120-162 184-242-86 6-176 16-260 30 92-48 186-82 286-106 30-7 54-20 68-42-56-104-166-214-306-328z"/>
</svg>"""


def ensure_dirs() -> None:
    for path in (RELEASES_DIR, STAGING_DIR, CATALOG_DIR, CATALOG_DIR / "plugins", SOURCES_DIR, PATCHER_DIR):
        path.mkdir(parents=True, exist_ok=True)
    catalog_file = CATALOG_DIR / "catalog.json"
    if not catalog_file.exists():
        catalog_file.write_text(
            json.dumps(
                {
                    "schemaVersion": 1,
                    "updatedAt": utc_now_iso(),
                    "plugins": [],
                },
                indent=2,
            )
            + "\n",
            encoding="utf-8",
        )


def utc_now_iso() -> str:
    return datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")


def sanitize_token(value: str, fallback: str) -> str:
    cleaned = re.sub(r"[^A-Za-z0-9._-]+", "-", value.strip()).strip("-")
    return cleaned or fallback


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        while chunk := handle.read(CHUNK_SIZE):
            digest.update(chunk)
    return digest.hexdigest()


def is_valid_ipa(path: Path) -> bool:
    if not path.is_file() or path.stat().st_size < 1024:
        return False
    try:
        with zipfile.ZipFile(path, "r") as zf:
            names = zf.namelist()
            return any(
                name.startswith("Payload/") and ".app/Info.plist" in name
                for name in names
            )
    except zipfile.BadZipFile:
        return False


def strip_ipa_to_lite(source_ipa: Path, dest_ipa: Path) -> dict[str, Any]:
    """Stream-copy IPA without PlugIns/*.appex and Watch/* for free Apple ID sideloading."""
    res = patch_ipa(source_ipa=source_ipa, output_ipa=dest_ipa, profile="lite")
    return {"removed": res.get("removedExtensions", [])}


def prune_old_releases(active_dir_name: str) -> list[str]:
    """Delete all release folders except the active one (and clean stale staging files)."""
    removed: list[str] = []
    for entry in RELEASES_DIR.iterdir():
        if entry.is_dir() and entry.name != active_dir_name:
            shutil.rmtree(entry, ignore_errors=True)
            removed.append(entry.name)
    now = time.time()
    for tmp in STAGING_DIR.iterdir():
        try:
            if now - tmp.stat().st_mtime > 300:
                if tmp.is_dir():
                    shutil.rmtree(tmp, ignore_errors=True)
                else:
                    tmp.unlink(missing_ok=True)
        except OSError:
            pass
    return removed


def load_latest_manifest() -> dict[str, Any] | None:
    if not MANIFEST_PATH.is_file():
        return None
    try:
        return json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
    except (json.JSONDecodeError, OSError):
        return None


def publish_local_ipa(
    uploaded_path: Path,
    version: str,
    build: str,
    variant: str,
    changelog: str,
) -> dict[str, Any]:
    if not is_valid_ipa(uploaded_path):
        raise ValueError("File is not a valid iOS IPA archive")

    rel_dir_name = f"v{version}-b{build}"
    target_dir = RELEASES_DIR / rel_dir_name
    target_dir.mkdir(parents=True, exist_ok=True)

    manifest = load_latest_manifest()
    if manifest and manifest.get("releaseDir") == rel_dir_name:
        variants_map = dict(manifest.get("variants", {}))
    else:
        variants_map = {}

    if variant == "full":
        full_name = f"Fgram-{version}-b{build}-Full.ipa"
        full_dest = target_dir / full_name
        shutil.move(str(uploaded_path), str(full_dest))
        variants_map["full"] = {
            "filename": full_name,
            "sizeBytes": full_dest.stat().st_size,
            "sha256": sha256_file(full_dest),
            "url": "/api/v1/download/full",
            "extensionsIncluded": True,
            "recommendedFor": ["ESign", "Feather", "KSign", "Scarlet"],
        }

        if "lite" not in variants_map or not (target_dir / variants_map["lite"]["filename"]).is_file():
            lite_name = f"Fgram-{version}-b{build}-Lite.ipa"
            lite_dest = target_dir / lite_name
            strip_info = strip_ipa_to_lite(full_dest, lite_dest)
            variants_map["lite"] = {
                "filename": lite_name,
                "sizeBytes": lite_dest.stat().st_size,
                "sha256": sha256_file(lite_dest),
                "url": "/api/v1/download/lite",
                "extensionsIncluded": False,
                "removedExtensions": strip_info["removed"],
                "recommendedFor": ["AltStore", "SideStore", "Sideloadly"],
            }
    else:
        lite_name = f"Fgram-{version}-b{build}-Lite.ipa"
        lite_dest = target_dir / lite_name
        shutil.move(str(uploaded_path), str(lite_dest))
        variants_map["lite"] = {
            "filename": lite_name,
            "sizeBytes": lite_dest.stat().st_size,
            "sha256": sha256_file(lite_dest),
            "url": "/api/v1/download/lite",
            "extensionsIncluded": False,
            "recommendedFor": ["AltStore", "SideStore", "Sideloadly"],
        }

    new_manifest = {
        "app": "Fgram",
        "telegramBase": "13.5",
        "version": version,
        "build": build,
        "changelog": changelog or f"Fgram {version} (build {build})",
        "releaseDir": rel_dir_name,
        "updatedAt": utc_now_iso(),
        "variants": variants_map,
    }
    tmp_manifest = MANIFEST_PATH.with_suffix(".json.tmp")
    tmp_manifest.write_text(json.dumps(new_manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    os.replace(tmp_manifest, MANIFEST_PATH)

    pruned = prune_old_releases(rel_dir_name)
    disk = shutil.disk_usage(DATA_DIR)
    return {
        "status": "published",
        "release": new_manifest,
        "prunedReleases": pruned,
        "serverDiskFreeMB": round(disk.free / (1024 * 1024), 1),
    }


def sync_from_github() -> dict[str, Any]:
    """Pull latest compiled IPA from GitHub Releases into local Pi storage (keeps 1 release)."""
    if not GITHUB_REPO:
        return {"status": "skipped", "reason": "FGRAM_GITHUB_REPO not configured"}
    if not SYNC_LOCK.acquire(blocking=False):
        return {"status": "already_running"}

    LAST_SYNC_STATUS["running"] = True
    LAST_SYNC_STATUS["lastError"] = None
    try:
        headers = {"User-Agent": "fgram-pi-sync", "Accept": "application/vnd.github+json"}
        if GITHUB_TOKEN:
            headers["Authorization"] = f"Bearer {GITHUB_TOKEN}"
        req = urllib.request.Request(
            f"https://api.github.com/repos/{GITHUB_REPO}/releases/latest",
            headers=headers,
        )
        with urllib.request.urlopen(req, timeout=25) as resp:
            latest = json.loads(resp.read().decode("utf-8"))

        tag = sanitize_token(latest.get("tag_name", "13.5").lstrip("v"), "13.5")
        build_id = sanitize_token(str(latest.get("id", "1")), "1")

        curr = load_latest_manifest()
        if curr and curr.get("version") == tag and str(curr.get("build")) == build_id:
            patcher_res = sync_patcher_from_github()
            sources_res = sync_repo_sources()
            res = {
                "status": "up_to_date",
                "version": tag,
                "build": build_id,
                "patcher": patcher_res.get("status"),
                "sourcesSynced": bool(sources_res.get("synced")),
            }
            LAST_SYNC_STATUS["lastSyncAt"] = utc_now_iso()
            LAST_SYNC_STATUS["lastResult"] = res
            return res

        assets = latest.get("assets", [])
        full_asset = next(
            (a for a in assets if a["name"].lower().endswith("-full.ipa") or a["name"].lower() == "fgram.ipa"),
            None,
        )
        lite_asset = next(
            (a for a in assets if a["name"].lower().endswith("-lite.ipa")),
            None,
        )
        chosen = full_asset or lite_asset
        if not chosen:
            res = {"status": "no_ipa_asset", "version": tag}
            LAST_SYNC_STATUS["lastSyncAt"] = utc_now_iso()
            LAST_SYNC_STATUS["lastResult"] = res
            return res

        variant = "full" if chosen == full_asset else "lite"
        dl_headers = {"User-Agent": "fgram-pi-sync", "Accept": "application/octet-stream"}
        if GITHUB_TOKEN:
            dl_headers["Authorization"] = f"Bearer {GITHUB_TOKEN}"

        with UPLOAD_LOCK:
            stage_dir = Path(tempfile.mkdtemp(prefix="sync_", dir=STAGING_DIR))
            try:
                ipa_tmp = stage_dir / chosen["name"]
                dl_req = urllib.request.Request(chosen["url"], headers=dl_headers)
                with urllib.request.urlopen(dl_req, timeout=600) as resp, ipa_tmp.open("wb") as out:
                    while chunk := resp.read(CHUNK_SIZE):
                        out.write(chunk)
                published = publish_local_ipa(
                    ipa_tmp,
                    version=tag,
                    build=build_id,
                    variant=variant,
                    changelog=(latest.get("body") or f"Release {tag}")[:500],
                )
            finally:
                shutil.rmtree(stage_dir, ignore_errors=True)

        LAST_SYNC_STATUS["lastSyncAt"] = utc_now_iso()
        LAST_SYNC_STATUS["lastResult"] = {"status": "updated", "version": tag, "build": build_id}
        sync_patcher_from_github()
        sync_repo_sources()
        return published
    except Exception as exc:
        LAST_SYNC_STATUS["lastSyncAt"] = utc_now_iso()
        LAST_SYNC_STATUS["lastError"] = str(exc)
        return {"status": "error", "message": str(exc)}
    finally:
        LAST_SYNC_STATUS["running"] = False
        SYNC_LOCK.release()


def sync_repo_sources() -> dict[str, Any]:
    """Download Fgram project sources from GitHub main tarball into Pi storage & update plugin catalog."""
    if not GITHUB_REPO:
        return {"status": "skipped", "reason": "FGRAM_GITHUB_REPO not set"}
    headers = {"User-Agent": "fgram-pi-sources"}
    if GITHUB_TOKEN:
        headers["Authorization"] = f"Bearer {GITHUB_TOKEN}"
    tar_url = f"https://api.github.com/repos/{GITHUB_REPO}/tarball/main"
    stage_dir = Path(tempfile.mkdtemp(prefix="src_", dir=STAGING_DIR))
    try:
        tar_path = stage_dir / "main.tar.gz"
        req = urllib.request.Request(tar_url, headers=headers)
        with urllib.request.urlopen(req, timeout=60) as resp, tar_path.open("wb") as out:
            while chunk := resp.read(CHUNK_SIZE):
                out.write(chunk)

        extract_dir = stage_dir / "extracted"
        extract_dir.mkdir(parents=True, exist_ok=True)
        with tarfile.open(tar_path, "r:gz") as tf:
            for member in tf.getmembers():
                # Only extract source manifests, patches, Catalog, Scripts, Fgram (skip large icons archive duplication if unneeded)
                parts = member.name.split("/", 1)
                rel = parts[1] if len(parts) > 1 else ""
                if not rel or rel.startswith(("Fgram/", "Patches/", "Catalog/", "Scripts/", "config/")):
                    tf.extract(member, extract_dir)

        roots = [p for p in extract_dir.iterdir() if p.is_dir()]
        if not roots:
            return {"status": "error", "message": "Empty source archive"}
        src_root = roots[0]

        for sub in ("Fgram", "Patches", "Catalog", "Scripts", "config"):
            cand = src_root / sub
            if cand.exists():
                dest = SOURCES_DIR / sub
                if dest.exists():
                    shutil.rmtree(dest, ignore_errors=True)
                shutil.copytree(cand, dest)

        # Sync Catalog/ into active runtime CATALOG_DIR
        cat_src = SOURCES_DIR / "Catalog"
        if (cat_src / "catalog.json").is_file():
            shutil.copy2(cat_src / "catalog.json", CATALOG_DIR / "catalog.json")
        if (cat_src / "plugins").is_dir():
            for js in (cat_src / "plugins").glob("*.js"):
                shutil.copy2(js, CATALOG_DIR / "plugins" / js.name)

        meta = {
            "synced": True,
            "repo": GITHUB_REPO,
            "updatedAt": utc_now_iso(),
            "patchCount": len(list((SOURCES_DIR / "Patches").glob("*.patch"))) if (SOURCES_DIR / "Patches").is_dir() else 0,
        }
        SOURCES_META_PATH.write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")
        return meta
    except Exception as exc:
        return {"status": "error", "message": str(exc)}
    finally:
        shutil.rmtree(stage_dir, ignore_errors=True)


def _read_patcher_bundle_version(ipa_path: Path) -> tuple[str, str]:
    """Read CFBundleShortVersionString and CFBundleVersion from Payload/*.app/Info.plist."""
    try:
        with zipfile.ZipFile(ipa_path, "r") as zf:
            plist_name = next(
                (n for n in zf.namelist() if re.match(r"^Payload/[^/]+\.app/Info\.plist$", n)),
                None,
            )
            if plist_name:
                info = plistlib.loads(zf.read(plist_name))
                ver = str(info.get("CFBundleShortVersionString") or "1.0")
                bld = str(info.get("CFBundleVersion") or "1")
                return ver, bld
    except Exception:
        pass
    return "1.0", "1"


def sync_patcher_from_github() -> dict[str, Any]:
    """Pull FgramPatcher.ipa from patcher-latest GitHub Release if available."""
    if not GITHUB_REPO:
        return {"status": "skipped"}
    headers = {"User-Agent": "fgram-pi-patcher", "Accept": "application/vnd.github+json"}
    if GITHUB_TOKEN:
        headers["Authorization"] = f"Bearer {GITHUB_TOKEN}"
    try:
        req = urllib.request.Request(f"https://api.github.com/repos/{GITHUB_REPO}/releases/tags/patcher-latest", headers=headers)
        with urllib.request.urlopen(req, timeout=20) as resp:
            rel = json.loads(resp.read().decode("utf-8"))
        asset = next((a for a in rel.get("assets", []) if a["name"].endswith(".ipa")), None)
        if not asset:
            return {"status": "no_asset"}
        rel_id = str(rel.get("id", "1"))
        if PATCHER_META_PATH.is_file():
            curr = json.loads(PATCHER_META_PATH.read_text(encoding="utf-8"))
            if str(curr.get("releaseId")) == rel_id and (PATCHER_DIR / "FgramPatcher.ipa").is_file():
                return {"status": "up_to_date"}

        dest = PATCHER_DIR / "FgramPatcher.ipa"
        tmp = PATCHER_DIR / "FgramPatcher.ipa.tmp"
        dl_headers = {"User-Agent": "fgram-pi-patcher", "Accept": "application/octet-stream"}
        if GITHUB_TOKEN:
            dl_headers["Authorization"] = f"Bearer {GITHUB_TOKEN}"
        dl_req = urllib.request.Request(asset["url"], headers=dl_headers)
        with urllib.request.urlopen(dl_req, timeout=180) as resp, tmp.open("wb") as out:
            while chunk := resp.read(CHUNK_SIZE):
                out.write(chunk)
        os.replace(tmp, dest)
        ver, bld = _read_patcher_bundle_version(dest)
        meta = {
            "releaseId": rel_id,
            "filename": "FgramPatcher.ipa",
            "version": ver,
            "build": bld,
            "sizeBytes": dest.stat().st_size,
            "sha256": sha256_file(dest),
            "updatedAt": utc_now_iso(),
        }
        PATCHER_META_PATH.write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")
        return {"status": "updated", "meta": meta}
    except Exception as exc:
        return {"status": "error", "message": str(exc)}


def auto_sync_loop() -> None:
    time.sleep(8)
    while True:
        try:
            sync_from_github()
        except Exception:
            pass
        time.sleep(AUTO_SYNC_MINUTES * 60)


def verify_key(provided: str, expected: str) -> bool:
    if not expected or not provided:
        return False
    return hmac.compare_digest(provided.encode("utf-8"), expected.encode("utf-8"))


class ThreadingHTTPServer(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True


class FgramHandler(http.server.BaseHTTPRequestHandler):
    server_version = "FgramServer/2.0"

    def log_message(self, format: str, *args: Any) -> None:
        sys.stderr.write(f"[{utc_now_iso()}] {self.address_string()} - {format % args}\n")

    def _send_json(self, code: int, payload: dict[str, Any]) -> None:
        body = (json.dumps(payload, ensure_ascii=False, indent=2) + "\n").encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def _extract_api_key(self, query: dict[str, list[str]]) -> str:
        header_key = self.headers.get("X-API-Key", "").strip()
        if header_key:
            return header_key
        auth = self.headers.get("Authorization", "").strip()
        if auth.lower().startswith("bearer "):
            return auth[7:].strip()
        return (query.get("key", [""])[0] or "").strip()

    def do_HEAD(self) -> None:
        parsed = urllib.parse.urlparse(self.path)
        path = posixpath.normpath(parsed.path)
        self.send_response(200 if path in ("/", "/health", "/manifest.json", "/icon.svg") else 404)
        self.end_headers()

    def _require_client_auth(self, query: dict[str, list[str]]) -> bool:
        key = self._extract_api_key(query)
        if verify_key(key, CLIENT_API_KEY) or verify_key(key, UPLOAD_API_KEY):
            return True
        self._send_json(401, {"error": "unauthorized", "message": "Valid X-API-Key required"})
        return False

    def _require_upload_auth(self, query: dict[str, list[str]]) -> bool:
        key = self._extract_api_key(query)
        if verify_key(key, UPLOAD_API_KEY):
            return True
        self._send_json(401, {"error": "unauthorized", "message": "Valid upload X-API-Key required"})
        return False

    def _serve_file_with_range(self, file_path: Path, download_name: str, content_type: str) -> None:
        if not file_path.is_file():
            self._send_json(404, {"error": "not_found"})
            return
        total_size = file_path.stat().st_size
        range_header = self.headers.get("Range")
        start = 0
        end = total_size - 1
        status = 200

        if range_header and range_header.startswith("bytes="):
            spec = range_header[6:].split(",")[0].strip()
            if "-" in spec:
                s_part, e_part = spec.split("-", 1)
                if s_part:
                    start = int(s_part)
                    end = int(e_part) if e_part else total_size - 1
                elif e_part:
                    suffix = int(e_part)
                    start = max(0, total_size - suffix)
                    end = total_size - 1
                if start < 0 or end >= total_size or start > end:
                    self.send_response(416)
                    self.send_header("Content-Range", f"bytes */{total_size}")
                    self.end_headers()
                    return
                status = 206

        length = end - start + 1
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Length", str(length))
        self.send_header("Content-Disposition", f'attachment; filename="{download_name}"')
        if status == 206:
            self.send_header("Content-Range", f"bytes {start}-{end}/{total_size}")
        self.end_headers()

        remaining = length
        with file_path.open("rb") as handle:
            handle.seek(start)
            while remaining > 0:
                chunk = handle.read(min(CHUNK_SIZE, remaining))
                if not chunk:
                    break
                try:
                    self.wfile.write(chunk)
                except BrokenPipeError:
                    break
                remaining -= len(chunk)

    def do_GET(self) -> None:
        parsed = urllib.parse.urlparse(self.path)
        path = posixpath.normpath(parsed.path)
        query = urllib.parse.parse_qs(parsed.query)

        if path == "/health":
            disk = shutil.disk_usage(DATA_DIR)
            manifest = load_latest_manifest()
            self._send_json(
                200,
                {
                    "status": "ok",
                    "service": "fgram-server",
                    "time": utc_now_iso(),
                    "diskFreeMB": round(disk.free / (1024 * 1024), 1),
                    "diskTotalMB": round(disk.total / (1024 * 1024), 1),
                    "keepReleases": KEEP_RELEASES,
                    "currentVersion": manifest.get("version") if manifest else None,
                    "currentBuild": manifest.get("build") if manifest else None,
                    "sync": LAST_SYNC_STATUS,
                    "canDispatchBuild": bool(GITHUB_TOKEN),
                },
            )
            return

        if path == "/manifest.json":
            manifest_body = json.dumps(
                {
                    "name": "Fgram Patcher",
                    "short_name": "Fgram",
                    "start_url": "/",
                    "display": "standalone",
                    "background_color": "#969696",
                    "theme_color": "#141416",
                    "icons": [
                        {"src": "/icon.svg", "sizes": "any", "type": "image/svg+xml"}
                    ],
                },
                ensure_ascii=False,
            ).encode("utf-8")
            self.send_response(200)
            self.send_header("Content-Type", "application/manifest+json; charset=utf-8")
            self.send_header("Content-Length", str(len(manifest_body)))
            self.end_headers()
            self.wfile.write(manifest_body)
            return

        if path == "/icon.svg":
            svg_bytes = SWALLOW_SVG.encode("utf-8")
            self.send_response(200)
            self.send_header("Content-Type", "image/svg+xml; charset=utf-8")
            self.send_header("Content-Length", str(len(svg_bytes)))
            self.end_headers()
            self.wfile.write(svg_bytes)
            return

        if path == "/" or path == "/index.html":
            index_file = WEB_DIR / "index.html"
            if not index_file.is_file():
                self._send_json(404, {"error": "web_ui_missing"})
                return
            data = index_file.read_bytes()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(data)
            return

        if path == "/api/v1/releases/latest":
            if not self._require_client_auth(query):
                return
            manifest = load_latest_manifest()
            if not manifest:
                self._send_json(404, {"error": "no_release", "message": "No Fgram release uploaded yet"})
                return
            disk = shutil.disk_usage(DATA_DIR)
            response = dict(manifest)
            response["serverDiskFreeMB"] = round(disk.free / (1024 * 1024), 1)
            response["sync"] = LAST_SYNC_STATUS
            if PATCHER_META_PATH.is_file():
                try:
                    response["patcherApp"] = json.loads(PATCHER_META_PATH.read_text(encoding="utf-8"))
                except Exception:
                    pass
            if SOURCES_META_PATH.is_file():
                try:
                    response["sources"] = json.loads(SOURCES_META_PATH.read_text(encoding="utf-8"))
                except Exception:
                    pass
            self._send_json(200, response)
            return

        if path == "/api/v1/patcher/latest":
            if PATCHER_META_PATH.is_file() and (PATCHER_DIR / "FgramPatcher.ipa").is_file():
                self._send_json(200, json.loads(PATCHER_META_PATH.read_text(encoding="utf-8")))
            else:
                self._send_json(404, {"error": "patcher_not_synced"})
            return

        if path == "/api/v1/download/patcher":
            ipa = PATCHER_DIR / "FgramPatcher.ipa"
            if not ipa.is_file():
                sync_patcher_from_github()
            self._serve_file_with_range(ipa, "FgramPatcher.ipa", "application/octet-stream")
            return

        if path == "/api/v1/sources/status":
            if not self._require_client_auth(query):
                return
            if SOURCES_META_PATH.is_file():
                self._send_json(200, json.loads(SOURCES_META_PATH.read_text(encoding="utf-8")))
            else:
                self._send_json(200, {"synced": False})
            return

        if path == "/altstore.json":
            host = self.headers.get("Host") or f"192.168.1.159:{PORT}"
            scheme = "http"
            key_q = urllib.parse.urlencode({"key": CLIENT_API_KEY})
            apps = []
            manifest = load_latest_manifest()
            if manifest and "lite" in manifest.get("variants", {}):
                lv = manifest["variants"]["lite"]
                apps.append({
                    "name": "Fgram",
                    "bundleIdentifier": "ph.telegra.Telegraph",
                    "developerName": "Fgram",
                    "subtitle": "Monochrome Minimalist Telegram 13.5",
                    "version": manifest.get("version", "13.5").split("-")[0],
                    "versionDate": manifest.get("updatedAt", utc_now_iso()),
                    "downloadURL": f"{scheme}://{host}/api/v1/download/lite?{key_q}",
                    "localizedDescription": "Fgram mod на базе Telegram 13.5 в едином серо-белом стиле.",
                    "iconURL": f"{scheme}://{host}/icon.svg",
                    "size": lv.get("sizeBytes", 0),
                })
            if PATCHER_META_PATH.is_file() and (PATCHER_DIR / "FgramPatcher.ipa").is_file():
                pm = json.loads(PATCHER_META_PATH.read_text(encoding="utf-8"))
                apps.append({
                    "name": "Fgram Patcher",
                    "bundleIdentifier": "com.fgram.patcher",
                    "developerName": "Fgram",
                    "subtitle": "Сборщик и патчер Fgram IPA прямо на iPhone",
                    "version": pm.get("version", "1.0"),
                    "versionDate": pm.get("updatedAt", utc_now_iso()),
                    "downloadURL": f"{scheme}://{host}/api/v1/download/patcher",
                    "localizedDescription": "Собирает Full/Lite IPA через Raspberry Pi или локально на телефоне.",
                    "iconURL": f"{scheme}://{host}/icon.svg",
                    "size": pm.get("sizeBytes", 0),
                })
            self._send_json(200, {
                "name": "Fgram Repo",
                "identifier": "com.fgram.repo",
                "sourceURL": f"{scheme}://{host}/altstore.json",
                "apps": apps,
            })
            return

        if path.startswith("/api/v1/download/"):
            if not self._require_client_auth(query):
                return
            variant = path.split("/")[-1].lower()
            if variant not in ("full", "lite"):
                self._send_json(400, {"error": "invalid_variant", "allowed": ["full", "lite"]})
                return
            manifest = load_latest_manifest()
            if not manifest or variant not in manifest.get("variants", {}):
                self._send_json(404, {"error": "variant_not_found"})
                return
            rel_dir = RELEASES_DIR / manifest["releaseDir"]
            file_info = manifest["variants"][variant]
            file_path = rel_dir / file_info["filename"]
            self._serve_file_with_range(file_path, file_info["filename"], "application/octet-stream")
            return

        if path == "/api/v1/patch-ipa":
            if not self._require_client_auth(query):
                return
            params = {
                "variant": (query.get("variant", ["lite"])[0] or "lite").lower(),
                "displayName": query.get("name", [""])[0] or "",
                "bundleId": query.get("bundleId", [""])[0] or "",
                "iconPreset": query.get("icon", ["default"])[0] or "default",
                "fgramDefaults": {
                    "themeStyle": query.get("theme", ["monochromeSystem"])[0] or "monochromeSystem",
                    "cancelSendDelayEnabled": (query.get("cancelSend", ["true"])[0] != "false"),
                    "hideStoriesBar": (query.get("hideStories", ["false"])[0] == "true"),
                    "hideOnlineStatus": (query.get("hideOnline", ["false"])[0] == "true"),
                    "showDeletedMessages": (query.get("showDeleted", ["false"])[0] == "true"),
                },
                "pluginIds": [x for x in (query.get("plugins", [""])[0] or "").split(",") if x],
            }
            self._serve_custom_patched_ipa(params)
            return

        if path == "/api/v1/plugins/catalog":
            if not self._require_client_auth(query):
                return
            catalog_path = CATALOG_DIR / "catalog.json"
            if not catalog_path.is_file():
                self._send_json(404, {"error": "catalog_missing"})
                return
            data = catalog_path.read_bytes()
            self.send_response(200)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(data)
            return

        if path.startswith("/api/v1/plugins/file/"):
            if not self._require_client_auth(query):
                return
            filename = os.path.basename(path[len("/api/v1/plugins/file/"):])
            if not filename.endswith(".js"):
                self._send_json(400, {"error": "invalid_plugin_file"})
                return
            plugin_path = CATALOG_DIR / "plugins" / filename
            self._serve_file_with_range(plugin_path, filename, "application/javascript; charset=utf-8")
            return

        self._send_json(404, {"error": "not_found"})

    def do_POST(self) -> None:
        parsed = urllib.parse.urlparse(self.path)
        path = posixpath.normpath(parsed.path)
        query = urllib.parse.parse_qs(parsed.query)

        if path == "/api/v1/patch-ipa":
            if not self._require_client_auth(query):
                return
            length = int(self.headers.get("Content-Length", "0"))
            body: dict[str, Any] = {}
            if length > 0:
                if length > 1024 * 1024:
                    self._send_json(400, {"error": "payload_too_large"})
                    return
                try:
                    body = json.loads(self.rfile.read(length).decode("utf-8"))
                except (UnicodeDecodeError, json.JSONDecodeError):
                    self._send_json(400, {"error": "invalid_json"})
                    return
            self._serve_custom_patched_ipa(body)
            return

        if path == "/api/v1/sources/sync":
            if not self._require_client_auth(query):
                return
            res = sync_repo_sources()
            code = 200 if res.get("status") != "error" else 502
            self._send_json(code, res)
            return

        if path == "/api/v1/sync-github":
            if not self._require_client_auth(query):
                return
            res = sync_from_github()
            code = 200 if res.get("status") != "error" else 502
            self._send_json(code, res)
            return

        if path == "/api/v1/trigger-build":
            if not self._require_client_auth(query):
                return
            if not GITHUB_TOKEN or not GITHUB_REPO:
                self._send_json(
                    400,
                    {
                        "error": "missing_github_token",
                        "message": "Укажите FGRAM_GITHUB_TOKEN в .env на Raspberry Pi для удалённого запуска сборки.",
                    },
                )
                return
            try:
                manifest = load_latest_manifest()
                next_build = str(int(manifest.get("build", "1000")) + 1) if manifest else str(int(time.time()) % 90000 + 1000)
                req = urllib.request.Request(
                    f"https://api.github.com/repos/{GITHUB_REPO}/actions/workflows/build-ipa.yml/dispatches",
                    data=json.dumps({"ref": "main", "inputs": {"build_number": next_build}}).encode("utf-8"),
                    method="POST",
                    headers={
                        "User-Agent": "fgram-pi-builder",
                        "Accept": "application/vnd.github+json",
                        "Authorization": f"Bearer {GITHUB_TOKEN}",
                        "Content-Type": "application/json",
                    },
                )
                with urllib.request.urlopen(req, timeout=20):
                    pass
                self._send_json(202, {"status": "dispatched", "buildNumber": next_build})
            except Exception as exc:
                self._send_json(502, {"error": "dispatch_failed", "message": str(exc)})
            return

        if path == "/api/v1/releases/upload":
            if not self._require_upload_auth(query):
                return
            self._handle_release_upload(query)
            return

        if path == "/api/v1/releases/purge":
            if not self._require_upload_auth(query):
                return
            with UPLOAD_LOCK:
                if MANIFEST_PATH.exists():
                    MANIFEST_PATH.unlink()
                removed = prune_old_releases("__none__")
            self._send_json(200, {"status": "purged", "removed": removed})
            return

        if path == "/api/v1/plugins/sync":
            if not self._require_upload_auth(query):
                return
            self._handle_plugin_sync(query)
            return

        self._send_json(404, {"error": "not_found"})

    def _serve_custom_patched_ipa(self, params: dict[str, Any]) -> None:
        manifest = load_latest_manifest()
        if not manifest:
            self._send_json(404, {"error": "no_release", "message": "На сервере ещё нет базового IPA"})
            return

        variant = str(params.get("variant", "lite")).lower()
        if variant not in ("full", "lite"):
            self._send_json(400, {"error": "invalid_variant"})
            return

        variants = manifest.get("variants", {})
        base_variant = "full" if "full" in variants else variant
        if base_variant not in variants:
            self._send_json(404, {"error": "variant_not_found"})
            return

        source_ipa = RELEASES_DIR / manifest["releaseDir"] / variants[base_variant]["filename"]
        if not source_ipa.is_file():
            self._send_json(404, {"error": "source_ipa_missing"})
            return

        display_name = (str(params.get("displayName") or "").strip()) or None
        bundle_id = (str(params.get("bundleId") or "").strip()) or None
        icon_preset = (str(params.get("iconPreset") or "default").strip().lower()) or "default"

        fgram_defaults = params.get("fgramDefaults")
        if not isinstance(fgram_defaults, dict):
            fgram_defaults = {}
        fgram_defaults["serverApiKey"] = CLIENT_API_KEY

        plugin_ids = params.get("pluginIds") or []
        bundled_plugins: dict[str, bytes] = {}
        catalog_path = CATALOG_DIR / "catalog.json"
        if isinstance(plugin_ids, list) and plugin_ids and catalog_path.is_file():
            try:
                catalog = json.loads(catalog_path.read_text(encoding="utf-8"))
                by_id = {p["id"]: p for p in catalog.get("plugins", []) if isinstance(p, dict) and "id" in p}
                selected_ids: list[str] = []
                for pid in plugin_ids:
                    entry = by_id.get(str(pid))
                    if not entry:
                        continue
                    fname = os.path.basename(str(entry.get("file", "")))
                    pfile = CATALOG_DIR / "plugins" / fname
                    if fname.endswith(".js") and pfile.is_file():
                        bundled_plugins[fname] = pfile.read_bytes()
                        selected_ids.append(str(pid))
                if selected_ids:
                    fgram_defaults["enabledPluginIds"] = selected_ids
            except Exception:
                pass

        safe_name = sanitize_token(display_name or "Fgram", "Fgram")
        ver = manifest.get("version", "13.5")
        out_name = f"{safe_name}-{ver}-{'Full' if variant == 'full' else 'Lite'}.ipa"
        stage_dir = Path(tempfile.mkdtemp(prefix="custom_", dir=STAGING_DIR))
        out_ipa = stage_dir / out_name
        try:
            patch_ipa(
                source_ipa=source_ipa,
                output_ipa=out_ipa,
                profile=variant,
                display_name=display_name,
                bundle_id=bundle_id,
                icon_preset=icon_preset,
                fgram_defaults=fgram_defaults,
                bundled_plugins=bundled_plugins or None,
            )
            self._serve_file_with_range(out_ipa, out_name, "application/octet-stream")
        except Exception as exc:
            self._send_json(500, {"error": "patch_failed", "message": str(exc)})
        finally:
            shutil.rmtree(stage_dir, ignore_errors=True)

    def _handle_release_upload(self, query: dict[str, list[str]]) -> None:
        content_length_raw = self.headers.get("Content-Length")
        if not content_length_raw:
            self._send_json(411, {"error": "length_required"})
            return
        content_length = int(content_length_raw)
        if content_length <= 0:
            self._send_json(400, {"error": "empty_body"})
            return

        version = sanitize_token(
            query.get("version", [self.headers.get("X-Fgram-Version", "13.5")])[0], "13.5"
        )
        build = sanitize_token(
            query.get("build", [self.headers.get("X-Fgram-Build", str(int(time.time())))])[0],
            "1",
        )
        changelog = query.get("changelog", [self.headers.get("X-Fgram-Changelog", "")])[0].strip()
        variant = query.get("variant", [self.headers.get("X-Fgram-Variant", "full")])[0].lower()
        if variant not in ("full", "lite"):
            self._send_json(400, {"error": "invalid_variant"})
            return

        with UPLOAD_LOCK:
            stage_dir = Path(tempfile.mkdtemp(prefix="upload_", dir=STAGING_DIR))
            try:
                uploaded_path = stage_dir / f"uploaded-{variant}.ipa"
                remaining = content_length
                with uploaded_path.open("wb") as out:
                    while remaining > 0:
                        chunk = self.rfile.read(min(CHUNK_SIZE, remaining))
                        if not chunk:
                            raise EOFError("Incomplete upload stream")
                        out.write(chunk)
                        remaining -= len(chunk)

                res = publish_local_ipa(
                    uploaded_path,
                    version=version,
                    build=build,
                    variant=variant,
                    changelog=changelog,
                )
                self._send_json(200, res)
            except ValueError as exc:
                self._send_json(400, {"error": "invalid_ipa", "message": str(exc)})
            except Exception as exc:
                self._send_json(500, {"error": "upload_failed", "message": str(exc)})
            finally:
                shutil.rmtree(stage_dir, ignore_errors=True)

    def _handle_plugin_sync(self, query: dict[str, list[str]]) -> None:
        content_length = int(self.headers.get("Content-Length", "0"))
        if content_length <= 0 or content_length > 10 * 1024 * 1024:
            self._send_json(400, {"error": "invalid_payload_size"})
            return
        raw = self.rfile.read(content_length)
        target_name = query.get("file", ["catalog.json"])[0]
        if target_name == "catalog.json":
            try:
                json.loads(raw.decode("utf-8"))
            except (UnicodeDecodeError, json.JSONDecodeError):
                self._send_json(400, {"error": "invalid_catalog_json"})
                return
            (CATALOG_DIR / "catalog.json").write_bytes(raw)
            self._send_json(200, {"status": "updated", "file": "catalog.json"})
            return
        safe_name = os.path.basename(target_name)
        if not safe_name.endswith(".js"):
            self._send_json(400, {"error": "invalid_plugin_filename"})
            return
        (CATALOG_DIR / "plugins" / safe_name).write_bytes(raw)
        self._send_json(200, {"status": "updated", "file": f"plugins/{safe_name}"})


def main() -> None:
    ensure_dirs()
    if not CLIENT_API_KEY or not UPLOAD_API_KEY:
        sys.stderr.write("ERROR: FGRAM_CLIENT_API_KEY and FGRAM_UPLOAD_API_KEY must be configured in .env\n")
        sys.exit(1)
    threading.Thread(target=auto_sync_loop, daemon=True).start()
    server = ThreadingHTTPServer((HOST, PORT), FgramHandler)
    sys.stderr.write(f"Fgram Server listening on http://{HOST}:{PORT} (keep_releases={KEEP_RELEASES})\n")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
