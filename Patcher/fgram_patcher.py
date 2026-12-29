#!/usr/bin/env python3
"""Fgram Patcher — standalone desktop monochrome Bento UI + Pi API client + IPA builder."""

from __future__ import annotations

import argparse
import http.server
import json
import os
import posixpath
import shutil
import socketserver
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import webbrowser
from pathlib import Path
from typing import Any

from ipa_patcher import inspect_ipa, patch_ipa, sha256_file

BASE_DIR = Path(__file__).resolve().parent
REPO_CATALOG_DIR = BASE_DIR.parent / "Catalog"
CONFIG_PATH = BASE_DIR / "config.json"
EXAMPLE_CONFIG_PATH = BASE_DIR / "config.example.json"
UI_DIR = BASE_DIR / "ui"
CACHE_DIR = BASE_DIR / "cache"
OUTPUT_DIR = BASE_DIR / "output"

STATE_LOCK = threading.Lock()
STATE: dict[str, Any] = {
    "serverOnline": False,
    "lastCheckedAt": None,
    "lastError": None,
    "latestRelease": None,
    "plugins": [],
    "taskStatus": "idle",
    "taskProgress": 0,
    "taskMessage": "Готов к работе",
    "lastPatched": None,
}


def ensure_runtime_dirs() -> None:
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)


def load_config() -> dict[str, Any]:
    target = CONFIG_PATH if CONFIG_PATH.is_file() else EXAMPLE_CONFIG_PATH
    if not target.is_file():
        return {
            "serverUrl": "http://192.168.1.159:8890",
            "apiKey": "",
            "autoCheckUpdates": True,
            "checkIntervalMinutes": 30,
            "defaultProfile": "lite",
            "defaultBundleName": "Fgram",
            "defaultBundleId": "",
        }
    return json.loads(target.read_text(encoding="utf-8"))


def save_config(new_cfg: dict[str, Any]) -> dict[str, Any]:
    cfg = load_config()
    for key in (
        "serverUrl",
        "apiKey",
        "autoCheckUpdates",
        "checkIntervalMinutes",
        "defaultProfile",
        "defaultBundleName",
        "defaultBundleId",
    ):
        if key in new_cfg:
            cfg[key] = new_cfg[key]
    CONFIG_PATH.write_text(json.dumps(cfg, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return cfg


def load_local_catalog() -> list[dict[str, Any]]:
    cat_file = REPO_CATALOG_DIR / "catalog.json"
    if not cat_file.is_file():
        return []
    try:
        return json.loads(cat_file.read_text(encoding="utf-8")).get("plugins", [])
    except Exception:
        return []


def check_server_updates() -> dict[str, Any]:
    cfg = load_config()
    server_url = str(cfg.get("serverUrl", "")).rstrip("/")
    api_key = str(cfg.get("apiKey", "")).strip()
    now_str = time.strftime("%Y-%m-%d %H:%M:%S")

    plugins_list = load_local_catalog()

    if not server_url or not api_key or api_key.startswith("REPLACE_"):
        with STATE_LOCK:
            STATE["serverOnline"] = False
            STATE["lastCheckedAt"] = now_str
            STATE["lastError"] = "Укажите API ключ сервера обновлений"
            STATE["plugins"] = plugins_list
        return dict(STATE)

    try:
        req = urllib.request.Request(
            f"{server_url}/api/v1/releases/latest",
            headers={"X-API-Key": api_key, "User-Agent": "FgramPatcher/2.0"},
        )
        with urllib.request.urlopen(req, timeout=10) as resp:
            data = json.loads(resp.read().decode("utf-8"))

        # Fetch server plugin catalog if reachable
        try:
            creq = urllib.request.Request(
                f"{server_url}/api/v1/plugins/catalog",
                headers={"X-API-Key": api_key, "User-Agent": "FgramPatcher/2.0"},
            )
            with urllib.request.urlopen(creq, timeout=6) as cresp:
                plugins_list = json.loads(cresp.read().decode("utf-8")).get("plugins", plugins_list)
        except Exception:
            pass

        with STATE_LOCK:
            STATE["serverOnline"] = True
            STATE["lastCheckedAt"] = now_str
            STATE["lastError"] = None
            STATE["latestRelease"] = data
            STATE["plugins"] = plugins_list
    except urllib.error.HTTPError as exc:
        msg = f"HTTP {exc.code}"
        try:
            err_body = json.loads(exc.read().decode("utf-8"))
            msg = err_body.get("message") or err_body.get("error") or msg
        except Exception:
            pass
        online = exc.code == 404
        with STATE_LOCK:
            STATE["serverOnline"] = online
            STATE["lastCheckedAt"] = now_str
            STATE["lastError"] = msg
            STATE["plugins"] = plugins_list
            if online:
                STATE["latestRelease"] = None
    except Exception as exc:
        with STATE_LOCK:
            STATE["serverOnline"] = False
            STATE["lastCheckedAt"] = now_str
            STATE["lastError"] = str(exc)
            STATE["plugins"] = plugins_list
    return dict(STATE)


def trigger_pi_sync() -> dict[str, Any]:
    cfg = load_config()
    server_url = str(cfg.get("serverUrl", "")).rstrip("/")
    api_key = str(cfg.get("apiKey", "")).strip()
    if not server_url or not api_key:
        raise RuntimeError("Сначала укажите URL сервера и API ключ")
    req = urllib.request.Request(
        f"{server_url}/api/v1/sync-github",
        data=b"{}",
        method="POST",
        headers={"X-API-Key": api_key, "User-Agent": "FgramPatcher/2.0"},
    )
    with urllib.request.urlopen(req, timeout=180) as resp:
        res = json.loads(resp.read().decode("utf-8"))
    check_server_updates()
    return res


def prune_cache(keep_file: Path) -> None:
    """Keep only the newest downloaded base IPA locally so disk stays lean."""
    for item in CACHE_DIR.iterdir():
        if item != keep_file:
            if item.is_dir():
                shutil.rmtree(item, ignore_errors=True)
            else:
                item.unlink(missing_ok=True)


def download_from_server(variant: str) -> Path:
    cfg = load_config()
    server_url = str(cfg.get("serverUrl", "")).rstrip("/")
    api_key = str(cfg.get("apiKey", "")).strip()

    state = check_server_updates()
    latest = state.get("latestRelease")
    if not latest:
        raise RuntimeError(state.get("lastError") or "На сервере нет доступного релиза")

    variants = latest.get("variants") or {}
    if variant not in variants:
        fallback = "full" if "full" in variants else next(iter(variants), None)
        if not fallback:
            raise RuntimeError(f"Вариант '{variant}' отсутствует в текущем релизе")
        variant = fallback

    v_info = variants[variant]
    filename = v_info["filename"]
    expected_sha = v_info.get("sha256", "")
    total_bytes = int(v_info.get("sizeBytes") or 0)
    cached_path = CACHE_DIR / filename

    if cached_path.is_file() and expected_sha and sha256_file(cached_path) == expected_sha:
        with STATE_LOCK:
            STATE["taskProgress"] = 70
            STATE["taskMessage"] = f"Используется кэш базы {filename}"
        prune_cache(cached_path)
        return cached_path

    url = f"{server_url}/api/v1/download/{variant}"
    req = urllib.request.Request(url, headers={"X-API-Key": api_key, "User-Agent": "FgramPatcher/2.0"})
    tmp_path = cached_path.with_suffix(".ipa.part")

    with STATE_LOCK:
        STATE["taskStatus"] = "downloading"
        STATE["taskProgress"] = 5
        STATE["taskMessage"] = f"Загрузка {filename}..."

    downloaded = 0
    with urllib.request.urlopen(req, timeout=600) as resp, tmp_path.open("wb") as out:
        while chunk := resp.read(1024 * 512):
            out.write(chunk)
            downloaded += len(chunk)
            if total_bytes > 0:
                pct = min(70, int(downloaded * 70 / total_bytes))
                with STATE_LOCK:
                    STATE["taskProgress"] = pct
                    STATE["taskMessage"] = (
                        f"Загрузка {filename}: {downloaded / (1024*1024):.1f} / {total_bytes / (1024*1024):.1f} МБ"
                    )

    if expected_sha and sha256_file(tmp_path) != expected_sha:
        tmp_path.unlink(missing_ok=True)
        raise RuntimeError("Ошибка проверки SHA-256 при скачивании IPA")

    tmp_path.replace(cached_path)
    prune_cache(cached_path)
    return cached_path


def _resolve_plugins_bytes(plugin_ids: list[str]) -> tuple[dict[str, bytes], list[str]]:
    if not plugin_ids:
        return {}, []
    cfg = load_config()
    server_url = str(cfg.get("serverUrl", "")).rstrip("/")
    api_key = str(cfg.get("apiKey", "")).strip()

    with STATE_LOCK:
        catalog = list(STATE.get("plugins") or [])
    if not catalog:
        catalog = load_local_catalog()
    by_id = {p["id"]: p for p in catalog if isinstance(p, dict) and "id" in p}

    result: dict[str, bytes] = {}
    loaded_ids: list[str] = []
    for pid in plugin_ids:
        entry = by_id.get(pid)
        if not entry:
            continue
        fname = os.path.basename(str(entry.get("file", "")))
        if not fname.endswith(".js"):
            continue
        local_file = REPO_CATALOG_DIR / "plugins" / fname
        if local_file.is_file():
            result[fname] = local_file.read_bytes()
            loaded_ids.append(pid)
        elif server_url and api_key:
            try:
                req = urllib.request.Request(
                    f"{server_url}/api/v1/plugins/file/{urllib.parse.quote(fname)}",
                    headers={"X-API-Key": api_key},
                )
                with urllib.request.urlopen(req, timeout=15) as resp:
                    result[fname] = resp.read()
                loaded_ids.append(pid)
            except Exception:
                pass
    return result, loaded_ids


def run_download_and_patch(params: dict[str, Any]) -> dict[str, Any]:
    ensure_runtime_dirs()
    profile = params.get("profile", "lite")
    source_mode = params.get("sourceMode", "server")
    local_path_raw = (params.get("localPath") or "").strip()
    display_name = (params.get("displayName") or "").strip() or None
    bundle_id = (params.get("bundleId") or "").strip() or None
    icon_preset = (params.get("iconPreset") or "default").strip().lower() or "default"
    remove_extensions = params.get("removeExtensions") or []
    strip_watch = params.get("stripWatch")
    plugin_ids = params.get("pluginIds") or []

    cfg = load_config()
    fgram_defaults = params.get("fgramDefaults") or {}
    if not isinstance(fgram_defaults, dict):
        fgram_defaults = {}
    if cfg.get("apiKey"):
        fgram_defaults["serverApiKey"] = str(cfg["apiKey"])

    with STATE_LOCK:
        STATE["taskStatus"] = "working"
        STATE["taskProgress"] = 2
        STATE["taskMessage"] = "Подготовка..."

    try:
        bundled_plugins, loaded_plugin_ids = _resolve_plugins_bytes([str(x) for x in plugin_ids])
        if loaded_plugin_ids:
            fgram_defaults["enabledPluginIds"] = loaded_plugin_ids

        if source_mode == "local":
            if not local_path_raw:
                raise RuntimeError("Укажите путь к локальному .ipa файлу")
            source_ipa = Path(local_path_raw)
        else:
            needs_custom = bool(
                display_name
                or bundle_id
                or (icon_preset != "default")
                or fgram_defaults
                or bundled_plugins
            )
            if profile == "lite" and not needs_custom:
                source_ipa = download_from_server("lite")
            else:
                source_ipa = download_from_server("full")

        with STATE_LOCK:
            STATE["taskStatus"] = "patching"
            STATE["taskProgress"] = 78
            STATE["taskMessage"] = "Патчинг и упаковка IPA..."

        meta = inspect_ipa(source_ipa)
        ver = meta.get("version") or "13.5"
        suffix = "Full" if profile == "full" else "Lite"
        safe_name = "".join(c for c in (display_name or "Fgram") if c.isalnum() or c in "-_") or "Fgram"
        out_path = OUTPUT_DIR / f"{safe_name}-{ver}-{suffix}.ipa"

        for old in OUTPUT_DIR.glob("*.ipa"):
            if old != out_path:
                old.unlink(missing_ok=True)

        result = patch_ipa(
            source_ipa=source_ipa,
            output_ipa=out_path,
            profile=profile,
            remove_extensions=remove_extensions,
            strip_watch=strip_watch,
            display_name=display_name,
            bundle_id=bundle_id,
            icon_preset=icon_preset,
            fgram_defaults=fgram_defaults or None,
            bundled_plugins=bundled_plugins or None,
        )

        with STATE_LOCK:
            STATE["taskStatus"] = "done"
            STATE["taskProgress"] = 100
            STATE["taskMessage"] = f"Готово: {result['filename']}"
            STATE["lastPatched"] = result
        return result
    except Exception as exc:
        with STATE_LOCK:
            STATE["taskStatus"] = "error"
            STATE["taskProgress"] = 0
            STATE["taskMessage"] = f"Ошибка: {exc}"
        raise


def update_poller_loop() -> None:
    while True:
        cfg = load_config()
        if cfg.get("autoCheckUpdates", True):
            check_server_updates()
        interval = max(1, int(cfg.get("checkIntervalMinutes", 30)))
        time.sleep(interval * 60)


class PatcherHTTPServer(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True


class PatcherUIHandler(http.server.BaseHTTPRequestHandler):
    def log_message(self, format: str, *args: Any) -> None:
        pass

    def _send_json(self, code: int, payload: dict[str, Any]) -> None:
        raw = (json.dumps(payload, ensure_ascii=False, indent=2) + "\n").encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(raw)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(raw)

    def _read_json(self) -> dict[str, Any]:
        length = int(self.headers.get("Content-Length", "0"))
        if length <= 0:
            return {}
        return json.loads(self.rfile.read(length).decode("utf-8"))

    def do_GET(self) -> None:
        path = posixpath.normpath(urllib.parse.urlparse(self.path).path)
        if path in ("/", "/index.html"):
            html_file = UI_DIR / "index.html"
            if not html_file.is_file():
                self._send_json(404, {"error": "ui_missing"})
                return
            raw = html_file.read_bytes()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(raw)))
            self.end_headers()
            self.wfile.write(raw)
            return

        if path == "/local-api/state":
            cfg = load_config()
            outputs = [
                {"name": p.name, "path": str(p), "sizeBytes": p.stat().st_size}
                for p in sorted(OUTPUT_DIR.glob("*.ipa"))
            ]
            with STATE_LOCK:
                snapshot = dict(STATE)
            self._send_json(
                200,
                {
                    "config": cfg,
                    "state": snapshot,
                    "outputs": outputs,
                    "outputDir": str(OUTPUT_DIR),
                },
            )
            return

        self._send_json(404, {"error": "not_found"})

    def do_POST(self) -> None:
        path = posixpath.normpath(urllib.parse.urlparse(self.path).path)
        body = self._read_json()

        if path == "/local-api/check-updates":
            state = check_server_updates()
            self._send_json(200, state)
            return

        if path == "/local-api/sync-pi":
            try:
                res = trigger_pi_sync()
                self._send_json(200, {"sync": res, "state": check_server_updates()})
            except Exception as exc:
                self._send_json(502, {"error": str(exc)})
            return

        if path == "/local-api/save-config":
            updated = save_config(body)
            state = check_server_updates()
            self._send_json(200, {"config": updated, "state": state})
            return

        if path == "/local-api/inspect-ipa":
            try:
                info = inspect_ipa(Path(body.get("path", "")))
                self._send_json(200, info)
            except Exception as exc:
                self._send_json(400, {"error": str(exc)})
            return

        if path == "/local-api/download-and-patch":
            def worker() -> None:
                try:
                    run_download_and_patch(body)
                except Exception:
                    pass

            threading.Thread(target=worker, daemon=True).start()
            self._send_json(202, {"status": "started"})
            return

        if path == "/local-api/open-output":
            ensure_runtime_dirs()
            if sys.platform == "win32":
                os.startfile(str(OUTPUT_DIR))
            elif sys.platform == "darwin":
                subprocess.Popen(["open", str(OUTPUT_DIR)])
            else:
                subprocess.Popen(["xdg-open", str(OUTPUT_DIR)])
            self._send_json(200, {"status": "opened", "path": str(OUTPUT_DIR)})
            return

        self._send_json(404, {"error": "not_found"})


def open_app_window(url: str) -> None:
    """Open local UI in clean chromeless browser app window on Windows/macOS."""
    if sys.platform == "win32":
        candidates = [
            Path(os.environ.get("PROGRAMFILES(X86)", "")) / "Microsoft/Edge/Application/msedge.exe",
            Path(os.environ.get("PROGRAMFILES", "")) / "Microsoft/Edge/Application/msedge.exe",
            Path(os.environ.get("PROGRAMFILES", "")) / "Google/Chrome/Application/chrome.exe",
            Path(os.environ.get("PROGRAMFILES(X86)", "")) / "Google/Chrome/Application/chrome.exe",
        ]
        for exe in candidates:
            if exe.is_file():
                subprocess.Popen([str(exe), f"--app={url}", "--window-size=640,900"])
                return
    webbrowser.open(url)


def main() -> int:
    ensure_runtime_dirs()
    parser = argparse.ArgumentParser(description="Fgram IPA Patcher")
    parser.add_argument("--cli", action="store_true", help="Run without opening GUI window")
    parser.add_argument("--check", action="store_true", help="Check server updates and exit")
    parser.add_argument("--sync", action="store_true", help="Ask Pi server to sync latest GitHub release")
    parser.add_argument("--profile", choices=["full", "lite"], help="Patch profile")
    parser.add_argument("--ipa", help="Local IPA path (optional, defaults to Pi update server)")
    parser.add_argument("--name", help="Custom app display name")
    parser.add_argument("--bundle-id", help="Custom bundle identifier")
    parser.add_argument("--icon", default="default", help="Default icon preset: default, black, white, chrome, obsidian, ice")
    parser.add_argument("--port", type=int, default=0, help="Local UI HTTP port (0 = auto)")
    args = parser.parse_args()

    if args.sync:
        print(json.dumps(trigger_pi_sync(), ensure_ascii=False, indent=2))
        return 0

    if args.check:
        print(json.dumps(check_server_updates(), ensure_ascii=False, indent=2))
        return 0

    if args.cli or args.profile:
        res = run_download_and_patch(
            {
                "profile": args.profile or load_config().get("defaultProfile", "lite"),
                "sourceMode": "local" if args.ipa else "server",
                "localPath": args.ipa or "",
                "displayName": args.name or "",
                "bundleId": args.bundle_id or "",
                "iconPreset": args.icon or "default",
            }
        )
        print(json.dumps(res, ensure_ascii=False, indent=2))
        return 0

    threading.Thread(target=update_poller_loop, daemon=True).start()
    server = PatcherHTTPServer(("127.0.0.1", args.port), PatcherUIHandler)
    actual_port = server.server_address[1]
    url = f"http://127.0.0.1:{actual_port}/"
    print(f"Fgram Patcher UI: {url}")
    threading.Timer(0.4, lambda: open_app_window(url)).start()
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
