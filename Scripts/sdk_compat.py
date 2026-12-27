#!/usr/bin/env python3
"""Optional iOS < 27 SDK compatibility shims for building Telegram-iOS 13.5 on Xcode 26.x."""

from __future__ import annotations

import subprocess
import sys
from pathlib import Path


def detect_iphoneos_sdk_version() -> tuple[int, int] | None:
    if sys.platform != "darwin":
        return None
    try:
        raw = subprocess.check_output(
            ["xcrun", "--sdk", "iphoneos", "--show-sdk-version"],
            text=True,
        ).strip()
        parts = raw.split(".")
        major = int(parts[0])
        minor = int(parts[1]) if len(parts) > 1 else 0
        return (major, minor)
    except Exception:
        return None


def replace_exact(path: Path, old: str, new: str, count: int = 1) -> None:
    text = path.read_text(encoding="utf-8")
    actual = text.count(old)
    if actual != count:
        raise RuntimeError(f"{path}: expected {count} match(es), found {actual}")
    path.write_text(text.replace(old, new), encoding="utf-8")


def apply_xcode26_compat(upstream: Path) -> None:
    ver = detect_iphoneos_sdk_version()
    if ver is None or ver >= (27, 0):
        print(f"iPhoneOS SDK {ver} >= 27.0 (or non-macOS); skipping SDK < 27 compat shims.")
        return

    print(f"iPhoneOS SDK {ver[0]}.{ver[1]} < 27.0; applying Xcode 26 SDK compatibility shims...")

    # 1. Display/Source/ReservedArea.swift
    replace_exact(
        upstream / "submodules/Display/Source/ReservedArea.swift",
        """func activeOcclusionFrames(in view: UIView) -> [CGRect] {
    #if targetEnvironment(macCatalyst)
    // Catalyst: UIView.reservedRegions(kind:) (iOS 27.1) is absent from the Catalyst SDK and a Mac has no status corner.
    return []
    #else
    if #available(iOS 27.1, *) {
        return view.reservedRegions(kind: .occlusion).filter(\\.isActive).map(\\.frame)
    }
    return []
    #endif
}""",
        """func activeOcclusionFrames(in view: UIView) -> [CGRect] {
    return []
}""",
    )

    # 2. Display/Source/WindowContent.swift
    replace_exact(
        upstream / "submodules/Display/Source/WindowContent.swift",
        """    fileprivate var activeDivision: CGRect? {
        #if targetEnvironment(macCatalyst)
        // Catalyst: UIView.reservedRegions(kind:) (iOS 27.1) is absent from the Catalyst SDK and a Mac has no fold.
        return nil
        #else
        if #available(iOS 27.1, *) {
            return self.eventView.reservedRegions(kind: .division).first(where: \\.isActive)?.frame
        }
        return nil
        #endif
    }""",
        """    fileprivate var activeDivision: CGRect? {
        return nil
    }""",
    )

    # 3. DebugSettingsUI/Sources/SimPlanStatusCheck.swift (uses iOS 27 CTCellularPlanStatus)
    sim_path = upstream / "submodules/DebugSettingsUI/Sources/SimPlanStatusCheck.swift"
    sim_path.write_text(
        """import Foundation
import UIKit
import Display
import TelegramCore
import ComponentFlow
import AccountContext
import AlertComponent

func presentSimPlanStatusCheck(context: AccountContext, present: @escaping (ViewController) -> Void) {
    present(AlertScreen(context: context, content: [
        AnyComponentWithIdentity(id: "title", component: AnyComponent(AlertTitleComponent(title: "SIM Plan Check"))),
        AnyComponentWithIdentity(id: "text", component: AnyComponent(AlertTextComponent(content: .plain("Requires iOS 27 SDK."))))
    ], actions: [.init(title: "OK", type: .default)]))
}
""",
        encoding="utf-8",
    )

    # 4. TelegramCallsUI: ScreenCaptureKit on iOS requires iOS 27 SDK
    replace_exact(
        upstream / "submodules/TelegramCallsUI/BUILD",
        '"//conditions:default": ["-Wl,-weak_framework,ScreenCaptureKit"],',
        '"//conditions:default": [],',
    )
    replace_exact(
        upstream / "submodules/TelegramCallsUI/Sources/Screencast/ScreenCaptureKitScreencastSource.swift",
        "#if canImport(ScreenCaptureKit)",
        "#if false",
        count=4,
    )

    # 5. ShareScreen: avoid Xcode 26.6 SIL ownership verifier crash in OSSACompleteLifetime
    replace_exact(
        upstream / "submodules/TelegramUI/Components/ShareScreen/BUILD",
        """    copts = [
        "-warnings-as-errors",
    ],""",
        """    copts = [
        "-warnings-as-errors",
        "-Xfrontend",
        "-disable-sil-ownership-verifier",
    ],""",
    )
    print("Applied Xcode 26 SDK compatibility shims cleanly.")
