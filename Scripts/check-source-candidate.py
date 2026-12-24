#!/usr/bin/env python3
"""Check tracked sources or an unpacked source archive before sharing."""
from __future__ import annotations

import json
from pathlib import Path
import plistlib
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
LOCALES = {"en", "de", "ru", "zh-Hans"}
PRIVATE_NAMES = {".env", ".local", "data", "datasets", "captures", "private", "weights",
                 "models", "deriveddata", "xcuserdata", "secrets", "credentials.json"}
PRIVATE_SUFFIXES = (
    ".mlmodel", ".mlmodelc", ".mlpackage", ".onnx", ".pt", ".pth", ".safetensors", ".deflate",
    ".ipa", ".xcarchive", ".xcresult", ".xcuserstate", ".mobileprovision", ".provisionprofile",
    ".p8", ".p12", ".pfx", ".cer", ".pem", ".key", ".keychain", ".keychain-db",
)
ARTWORK = {".png", ".jpg", ".jpeg", ".gif", ".webp", ".svg", ".pdf", ".tiff", ".heic", ".avif"}
SIGNING = re.compile(r'\b(?:DEVELOPMENT_TEAM|DevelopmentTeam|PROVISIONING_PROFILE(?:_SPECIFIER)?'
                     r'|CODE_SIGN_IDENTITY)(?:\[[^\]]+\])?"?\s*=')


def require(condition: bool, issue: str) -> None:
    if not condition:
        raise ValueError(issue)


def source_paths() -> set[Path]:
    if not (ROOT / ".git").exists():
        return {p.relative_to(ROOT) for p in ROOT.rglob("*") if p.is_file() or p.is_symlink()}

    # Include force-added ignored files, but leave local captures and build output alone.
    entries = subprocess.check_output(["git", "ls-files", "--stage", "-z"], cwd=ROOT)
    paths = set()
    for entry in entries.decode().split("\0"):
        if entry:
            status, name = entry.split("\t", 1)
            mode, _, stage = status.split()
            require(mode in {"100644", "100755"} and stage == "0", f"Unsafe index entry: {name!r}")
            paths.add(Path(name))
    return paths


def check_sources(paths: set[Path]) -> None:
    artwork = Path("docs/artwork.md")
    for path in paths:
        file = ROOT / path
        require(not path.is_absolute() and ".." not in path.parts and "\\" not in str(path)
                and str(path).isprintable() and file.resolve() == file and file.is_file(),
                f"Unsafe or missing source: {str(path)!r}")
        for part in path.parts:
            name = part.casefold()
            require(name not in PRIVATE_NAMES and not name.startswith(".env.")
                    and not name.endswith(PRIVATE_SUFFIXES), f"Private or generated file: {path}")

    require(artwork in paths, "Missing artwork sources")
    credited = {Path(p) for p in re.findall(r"\]\(\.\./([^)]*)\)", (ROOT / artwork).read_text())}
    require(credited <= paths, f"Missing artwork links: {credited - paths}")
    for path in paths:
        data = (ROOT / path).read_bytes()
        require(not re.search(rb"-----BEGIN [\w ]*PRIVATE KEY-----", data), f"Private key in {path}")
        suffix = path.suffix.lower()
        if suffix in ARTWORK:
            require(bool(data) and path in credited, f"Document the source of {path} in {artwork}")
            if suffix == ".png":
                require(data.startswith(b"\x89PNG\r\n\x1a\n"), f"Invalid PNG: {path}")
            if suffix == ".webp":
                require(data.startswith(b"RIFF") and data[8:12] == b"WEBP", f"Invalid WebP: {path}")
            continue
        require(b"\0" not in data, f"Unexpected binary file: {path}")
        try:
            text = data.decode()
        except UnicodeDecodeError:
            raise ValueError(f"Unexpected binary file: {path}") from None
        if suffix in {".pbxproj", ".xcconfig", ".xcscheme"}:
            require(not SIGNING.search(text), f"Local signing settings in {path}")
            require(not re.search(r"/(?:Users|home|Volumes)/|\$\(SRCROOT\)/\.\./\.\./core", text),
                    f"Local or research path in {path}")


def run() -> None:
    paths = source_paths()
    check_sources(paths)

    def source(name: str) -> str:
        require(Path(name) in paths, f"Missing tracked file: {name}")
        return (ROOT / name).read_text()

    privacy = plistlib.loads(source("App/Resources/PrivacyInfo.xcprivacy").encode())
    require(privacy.get("NSPrivacyTracking") is False and privacy.get("NSPrivacyCollectedDataTypes") == [],
            "Review changes to the app's privacy disclosures")
    catalog = Path("App/Assets.xcassets/AppIcon.appiconset")
    icons = json.loads(source(str(catalog / "Contents.json")))["images"]
    require(any(icon.get("size") == "1024x1024" and catalog / icon.get("filename", "") in paths
                for icon in icons), "Missing iOS app icon")
    strings = json.loads(source("App/Resources/Localizable.xcstrings"))["strings"]
    for key in ("Privacy Policy", "Support", "Credits", "Datasets", "Project", "Licenses", "Open-source licenses",
                "Source code & rebuild instructions", "License text unavailable.",
                "Chinese Simplified (Pinyin fallback)", "Two-cell Simplified (Pinyin fallback)",
                "Chinese two-cell Simplified (Pinyin fallback)", "Couldn’t read this page", "Couldn’t read this sign"):
        require(set(strings[key]["localizations"]) == LOCALES, f"Incomplete localization: {key}")
    scan_ui_tests = source("AppUITests/ScanUITests.swift")
    for key in ("Two-cell Simplified (Pinyin fallback)", "Chinese two-cell Simplified (Pinyin fallback)"):
        russian = strings[key]["localizations"]["ru"]["stringUnit"]["value"]
        require(f'"{russian}"' in scan_ui_tests, f"Russian UI test no longer checks the bundled label: {key}")
    settings = source("App/Flow/SettingsView.swift")
    for page in ("support", "privacy"):
        require(f"https://debrailler.heyimjenya.dev/{page}/" in settings, f"Missing {page} link in Settings")
    credits = source("App/Flow/CreditsView.swift")
    for url in ("https://github.com/debrailler",
                "https://github.com/IlyaOvodov/AngelinaDataset",
                "https://github.com/yeluo1994/DSBI",
                "https://github.com/debrailler/debrailler-dataset"):
        require(url in credits, f"Dataset or project credit missing: {url}")
    require("TranslationLicenseNotice.bundled" in credits, "Open-source notice list not wired")
    for filename, text in {
        "App/Resources/Debrailler-LICENSE.txt": "MIT License",
        "App/Resources/Models-NOTICES.txt": "OpenMMLab RTMDet-s",
        "App/Resources/Rust-NOTICES.txt": "UNICODE LICENSE V3",
        "App/Resources/OpenCV-LICENSE.txt": "Apache License",
        "App/Resources/OpenCV-NOTICES.txt": "The name of Intel Corporation may not be used to endorse or promote products",
        "Sources/BrailleTranslation/Resources/Liblouis-LICENSE.txt": "GNU LESSER GENERAL PUBLIC LICENSE",
        "Sources/BrailleTranslation/Resources/Jieba-LICENSE.txt": "Copyright (c) 2013 Sun Junyi",
        "Sources/BrailleTranslation/Resources/Liblouis-NOTICES.txt": "The BRLTTY Team",
    }.items():
        require(text in source(filename), f"Missing bundled notice: {filename}")
    project = source("Debrailler.xcodeproj/project.pbxproj")
    require('ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;' in project, "App icon is not wired")
    require('relativePath = "../debrailler-core";' in project and "productName = DebraillerInference;" in project,
            "Sibling Core package is not wired")
    wrappers = [path for path in paths if path.match("App/Recognition/PrintedInterpoint/*.cpp")]
    require(bool(wrappers), "No native wrappers found")
    for path in wrappers:
        name = path.stem
        lines = [line for line in source(str(path)).splitlines() if not line.startswith("//")]
        require(lines == [f"#include <printed/{name}.cpp>"], f"Copied native implementation: {name}")
    samples = source("Tests/BrailleTranslationTests/BrailleTranslationTests.swift")
    require(not any(marker in samples for marker in ("SVNGCB1", "Shu Ting", "SYF+", "OPD+1", "DSBI")),
            "Retired dataset passages reappeared in app tests")
    print(f"Checked {len(paths)} files, artwork sources, bundled notices, localizations and Core linkage.")


if __name__ == "__main__":
    try:
        run()
    except (ValueError, KeyError, OSError, plistlib.InvalidFileException, subprocess.SubprocessError) as error:
        print(f"error: {error}", file=sys.stderr)
        raise SystemExit(1)
