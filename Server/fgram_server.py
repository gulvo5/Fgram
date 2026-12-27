#!/usr/bin/env python3
"""Fgram release & plugin update server for Raspberry Pi.

Features:
- Streaming upload & download (bounded memory for 1 GB RAM devices)
- Automatic Full -> Lite (.ipa without PlugIns/ and Watch/) packaging
- Strict retention policy (KEEP_RELEASES=1): deletes old releases on promotion
- Client API key auth for updates, downloads, and JS plugin catalog
- Upload/Admin API key auth for CI/script publishing
- Monochrome B&W Web Patcher UI on /
"""

from __future__ import annotations

import hmac
import hashlib
import http.server
import json
import os
import posixpath
import re
import shutil
import socketserver
import sys
import tempfile
import threading
import time
import urllib.parse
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

HOST = os.environ.get("FGRAM_HOST", "0.0.0.0")
PORT = int(os.environ.get("FGRAM_PORT", "8890"))
DATA_DIR = Path(os.environ.get("FGRAM_DATA_DIR", str(BASE_DIR / "storage")))
WEB_DIR = Path(os.environ.get("FGRAM_WEB_DIR", str(BASE_DIR / "web")))
CLIENT_API_KEY = os.environ.get("FGRAM_CLIENT_API_KEY", "")
UPLOAD_API_KEY = os.environ.get("FGRAM_UPLOAD_API_KEY", "")
KEEP_RELEASES = max(1, int(os.environ.get("FGRAM_KEEP_RELEASES", "1")))

RELEASES_DIR = DATA_DIR / "releases"
STAGING_DIR = DATA_DIR / "staging"
CATALOG_DIR = DATA_DIR / "catalog"
MANIFEST_PATH = RELEASES_DIR / "latest.json"

UPLOAD_LOCK = threading.Lock()
CHUNK_SIZE = 1024 * 1024  # 1 MiB streaming chunks


def ensure_dirs() -> None:
    for path in (RELEASES_DIR, STAGING_DIR, CATALOG_DIR, CATALOG_DIR / "plugins"):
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
    removed_extensions: list[str] = []
    seen_ext_dirs: set[str] = set()

    with zipfile.ZipFile(source_ipa, "r") as zin, zipfile.ZipFile(
        dest_ipa, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6
    ) as zout:
        for info in zin.infolist():
            parts = info.filename.split("/")
            # Expect Payload/<AppName>.app/<subpath...>
            if len(parts) >= 3 and parts[0] == "Payload" and parts[1].endswith(".app"):
                sub = parts[2]
                if sub == "PlugIns":
                    if len(parts) >= 4 and parts[3].endswith(".appex") and parts[3] not in seen_ext_dirs:
                        seen_ext_dirs.add(parts[3])
                        removed_extensions.append(parts[3])
                    continue
                if sub == "Watch":
                    if "Watch" not in seen_ext_dirs:
                        seen_ext_dirs.add("Watch")
                        removed_extensions.append("Watch")
                    continue

            new_info = zipfile.ZipInfo(filename=info.filename, date_time=info.date_time)
            new_info.compress_type = zipfile.ZIP_DEFLATED if not info.is_dir() else zipfile.ZIP_STORED
            new_info.external_attr = info.external_attr
            new_info.create_system = info.create_system

            if info.is_dir():
                zout.writestr(new_info, b"")
            else:
                with zin.open(info, "r") as src_stream:
                    # Handle symlinks stored in zip
                    if (info.external_attr >> 16) & 0o170000 == 0o120000:
                        zout.writestr(new_info, src_stream.read())
                    else:
                        with zout.open(new_info, "w") as dst_stream:
                            shutil.copyfileobj(src_stream, dst_stream, length=CHUNK_SIZE)

    return {"removed": sorted(removed_extensions)}


def prune_old_releases(active_dir_name: str) -> list[str]:
    """Delete all release folders except the active one (and clean old staging files)."""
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


def verify_key(provided: str, expected: str) -> bool:
    if not expected or not provided:
        return False
    return hmac.compare_digest(provided.encode("utf-8"), expected.encode("utf-8"))


class ThreadingHTTPServer(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True


class FgramHandler(http.server.BaseHTTPRequestHandler):
    server_version = "FgramServer/1.0"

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
                },
            )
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
            self._send_json(200, response)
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

                if not is_valid_ipa(uploaded_path):
                    self._send_json(400, {"error": "invalid_ipa", "message": "File is not a valid iOS IPA archive"})
                    return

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

                    # Automatically produce Lite variant if not separately uploaded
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
                self._send_json(
                    200,
                    {
                        "status": "published",
                        "release": new_manifest,
                        "prunedReleases": pruned,
                        "serverDiskFreeMB": round(disk.free / (1024 * 1024), 1),
                    },
                )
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
