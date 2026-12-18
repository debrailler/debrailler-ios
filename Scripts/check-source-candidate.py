#!/usr/bin/env python3
"""Check the staged source-only app. This is not a rights clearance."""
from __future__ import annotations

import json
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
APP_DIRS = {"App", "AppTests", "AppUITests", "Debrailler.xcodeproj", "Scripts", "Sources", "Tests", "Vendor"}
ROOT_FILES = {".gitignore", "LICENSE", "Package.swift", "README.md", "THIRD_PARTY_NOTICES.md"}
SOURCE_SUFFIXES = {".c", ".cpp", ".ctb", ".cti", ".dic", ".dis", ".h", ".hpp", ".json", ".md",
                   ".pbxproj", ".py", ".resolved", ".sh", ".swift", ".txt", ".utb", ".uti",
                   ".xcstrings", ".xcscheme"}
APP_PRIVACY = Path("App/Resources/PrivacyInfo.xcprivacy")
LOCALES = {"en", "de", "ru", "zh-Hans"}
NATIVE_FILES = {"binding", "dedup", "grid", "lattice", "pitch", "radial", "reader",
                "registration", "relief", "sparse_rows", "views"}


def require(condition: bool, issue: str) -> None:
    if not condition:
        raise ValueError(issue)


def source_paths() -> list[Path]:
    if (ROOT / ".git").exists():
        data = subprocess.run(
            ["git", "-C", str(ROOT), "ls-files", "-c", "-o", "--exclude-standard", "-z"],
            check=True, capture_output=True
        ).stdout
        return sorted({ROOT / p.decode() for p in data.split(b"\0") if p})
    return sorted(p for p in ROOT.rglob("*") if p.is_file() or p.is_symlink())


ASSET_LOOKUP = re.compile(
    r'\bImage\s*\(\s*(?:\.\w+|["]|decorative\s*:\s*["])'
    r'|\bColor\s*\(\s*["]'
    r'|\b(?:UIImage|NSImage|UIColor|NSColor)\s*\(\s*(?:named|resource)\s*:'
    r'|\b(?:ImageResource|ColorResource)\b'
)


def check_assetless_sources(paths: list[Path], project: str) -> None:
    # The source candidate contains no asset catalogs; fail on common generated or named lookups.
    for path in paths:
        if path.suffix == ".swift":
            match = ASSET_LOOKUP.search(path.read_text())
            require(match is None, f"Asset catalog lookup in source-only app: {path.relative_to(ROOT)}")
    require(not re.search(r"\.xcassets\b|\bASSETCATALOG_COMPILER_\w+", project),
            "Asset catalog reference in source-only Xcode project")


def run() -> None:
    paths = source_paths()
    for path in paths:
        relative = path.relative_to(ROOT)
        require(not path.is_symlink(), f"Unexpected symlink: {relative}")
        if len(relative.parts) == 1:
            require(relative.name in ROOT_FILES, f"Unexpected root file: {relative}")
        elif relative != APP_PRIVACY:
            require(relative.parts[0] in APP_DIRS and path.suffix in SOURCE_SUFFIXES,
                    f"Unexpected staged asset: {relative}")
    require((ROOT / APP_PRIVACY).is_file() and ROOT / APP_PRIVACY in paths,
            f"Missing app privacy manifest: {APP_PRIVACY}")
    strings = json.loads((ROOT / "App/Resources/Localizable.xcstrings").read_text())["strings"]
    for key in ("Credits", "Datasets", "Open-source licenses", "License text unavailable.",
                "Chinese Simplified (Pinyin fallback)", "Two-cell Simplified (Pinyin fallback)",
                "Chinese two-cell Simplified (Pinyin fallback)", "Couldn’t read this page", "Couldn’t read this sign"):
        require(set(strings[key]["localizations"]) == LOCALES, f"Incomplete localization: {key}")
    scan_ui_tests = (ROOT / "AppUITests/ScanUITests.swift").read_text()
    for key in ("Two-cell Simplified (Pinyin fallback)", "Chinese two-cell Simplified (Pinyin fallback)"):
        russian = strings[key]["localizations"]["ru"]["stringUnit"]["value"]
        require(f'"{russian}"' in scan_ui_tests, f"Russian UI test no longer checks the bundled label: {key}")
    credits = (ROOT / "App/Flow/CreditsView.swift").read_text()
    for url in ("https://github.com/IlyaOvodov/AngelinaDataset", "https://github.com/yeluo1994/DSBI"):
        require(url in credits, f"Dataset credit missing: {url}")
    require("TranslationLicenseNotice.bundled" in credits, "Open-source notice list not wired")
    for filename, text in {
        "App/Resources/OpenCV-LICENSE.txt": "Apache License",
        "Sources/BrailleTranslation/Resources/Liblouis-LICENSE.txt": "GNU LESSER GENERAL PUBLIC LICENSE",
        "Sources/BrailleTranslation/Resources/Jieba-LICENSE.txt": "Copyright (c) 2013 Sun Junyi",
        "Sources/BrailleTranslation/Resources/Liblouis-NOTICES.txt": "The BRLTTY Team",
    }.items():
        require(text in (ROOT / filename).read_text(), f"Missing bundled notice: {filename}")
    project = (ROOT / "Debrailler.xcodeproj/project.pbxproj").read_text()
    check_assetless_sources(paths, project)
    require('relativePath = "../debrailler-core";' in project and "productName = DebraillerInference;" in project,
            "Sibling Core package is not wired")
    require("$(SRCROOT)/../../core" not in project and not re.search(r"DEVELOPMENT_TEAM\s*=", project),
            "Research path or signing team leaked into project")
    wrappers = {p.stem: p for p in (ROOT / "App/Recognition/PrintedInterpoint").glob("*.cpp")}
    require(set(wrappers) == NATIVE_FILES, "Unexpected native wrapper membership")
    for name, path in wrappers.items():
        lines = [line for line in path.read_text().splitlines() if not line.startswith("//")]
        require(lines == [f"#include <printed/{name}.cpp>"], f"Copied native implementation: {name}")
    samples = (ROOT / "Tests/BrailleTranslationTests/BrailleTranslationTests.swift").read_text()
    require(not any(marker in samples for marker in ("SVNGCB1", "Shu Ting", "SYF+", "OPD+1", "DSBI")),
            "Retired dataset passages reappeared in app tests")
    print(f"Checked {len(paths)} source files, exact notice markers, localizations and sibling Core linkage.")


if __name__ == "__main__":
    try:
        run()
    except (ValueError, KeyError, OSError, subprocess.SubprocessError) as error:
        print(f"error: {error}", file=sys.stderr)
        raise SystemExit(1)
