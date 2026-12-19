#!/usr/bin/env python3
"""Check the staged source-only app. This is not a rights clearance."""
from __future__ import annotations

import hashlib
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
ICON_CATALOG = Path("App/Assets.xcassets")
ICON_SET = ICON_CATALOG / "AppIcon.appiconset"
ICON_FILES = {
    ICON_CATALOG / "Contents.json": "0fd49ba3c3585c709678e0046a821c3c60685ec7063720d30d3a3448be3a208b",
    ICON_SET / "Contents.json": "a772f44bf8f30d2a46a51115a8cb1c393c10da02adab8c8e6499432395d8ee33",
    ICON_SET / "BrailleD.png": "d782f8ba63df661bb56815b53ec2bb0ee4e7ff956fbeed20f797cbc163339316",
}
# Only the reviewed icon thumbnail and simulator captures belong in the README.
README_IMAGES = {
    Path("docs/images/icon.webp"): "9537c05a251f99c3407ed29cc2a1b43e29083f89f06dabf1d2cc7485e582a439",
    Path("docs/images/document.webp"): "b766b8af337175d9df41e885e485ffb56abac05563478d52b67fed8ddfaee193",
    Path("docs/images/sign-review.webp"): "29c2943f4eada6d82b11befc3c8574d7e5b628164b82ab7444522c39160af00c",
    Path("docs/images/sign-result.webp"): "3394f5fff87e24baac86faf1f34f33f900cca3894730131fc053118c8ef6992f",
}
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


def check_artwork(paths: list[Path], project: str) -> None:
    # The synchronized App group needs only this icon, with no in-app asset lookups.
    entries = {p.relative_to(ROOT) for p in (ROOT / ICON_CATALOG).rglob("*")}
    require(entries == set(ICON_FILES) | {ICON_SET}, "Unexpected or missing app icon catalog entries")
    for relative, digest in {**ICON_FILES, **README_IMAGES}.items():
        path = ROOT / relative
        require(path in paths and path.is_file() and path.resolve() == path,
                f"Missing or symlinked artwork: {relative}")
        require(hashlib.sha256(path.read_bytes()).hexdigest() == digest,
                f"Artwork differs from the reviewed file: {relative}")

    for path in paths:
        if path.suffix == ".swift":
            require(not ASSET_LOOKUP.search(path.read_text()),
                    f"Unexpected asset lookup: {path.relative_to(ROOT)}")
    setting = "ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;"
    configs = re.findall(r"buildSettings\s*=\s*\{([^{}]*)\};\s*name = (\w+);", project)
    wired = [name for block, name in configs
             if setting in block and "INFOPLIST_KEY_CFBundleDisplayName =" in block]
    require(sorted(wired) == ["Debug", "Release"] and project.count(setting) == 2,
            "Expected AppIcon on the Debug and Release app targets only")
    require(not re.search(r"\.xcassets\b|\bASSETCATALOG_COMPILER_\w+", project.replace(setting, "")),
            "Unexpected asset catalog reference in Xcode project")


def run() -> None:
    paths = source_paths()
    for path in paths:
        relative = path.relative_to(ROOT)
        require(not path.is_symlink(), f"Unexpected symlink: {relative}")
        if relative in ICON_FILES or relative in README_IMAGES:
            continue
        require(not any(part.lower().endswith(".xcassets") for part in relative.parts),
                f"Unexpected catalog entry: {relative}")
        if len(relative.parts) == 1:
            require(relative.name in ROOT_FILES, f"Unexpected root file: {relative}")
        elif relative != APP_PRIVACY:
            require(relative.parts[0] in APP_DIRS and path.suffix in SOURCE_SUFFIXES,
                    f"Unexpected staged asset: {relative}")
    require((ROOT / APP_PRIVACY).is_file() and ROOT / APP_PRIVACY in paths,
            f"Missing app privacy manifest: {APP_PRIVACY}")
    strings = json.loads((ROOT / "App/Resources/Localizable.xcstrings").read_text())["strings"]
    for key in ("Credits", "Datasets", "Project", "Licenses", "Open-source licenses",
                "Source code & rebuild instructions", "License text unavailable.",
                "Chinese Simplified (Pinyin fallback)", "Two-cell Simplified (Pinyin fallback)",
                "Chinese two-cell Simplified (Pinyin fallback)", "Couldn’t read this page", "Couldn’t read this sign"):
        require(set(strings[key]["localizations"]) == LOCALES, f"Incomplete localization: {key}")
    scan_ui_tests = (ROOT / "AppUITests/ScanUITests.swift").read_text()
    for key in ("Two-cell Simplified (Pinyin fallback)", "Chinese two-cell Simplified (Pinyin fallback)"):
        russian = strings[key]["localizations"]["ru"]["stringUnit"]["value"]
        require(f'"{russian}"' in scan_ui_tests, f"Russian UI test no longer checks the bundled label: {key}")
    credits = (ROOT / "App/Flow/CreditsView.swift").read_text()
    for url in ("https://github.com/debrailler",
                "https://github.com/IlyaOvodov/AngelinaDataset",
                "https://github.com/yeluo1994/DSBI",
                "https://github.com/debrailler/debrailler-dataset"):
        require(url in credits, f"Dataset or project credit missing: {url}")
    require("TranslationLicenseNotice.bundled" in credits, "Open-source notice list not wired")
    for filename, text in {
        "App/Resources/Debrailler-LICENSE.txt": "MIT License",
        "App/Resources/Models-NOTICES.txt": "OpenMMLab RTMDet-s",
        "App/Resources/OpenCV-LICENSE.txt": "Apache License",
        "App/Resources/OpenCV-NOTICES.txt": "The name of Intel Corporation may not be used to endorse or promote products",
        "Sources/BrailleTranslation/Resources/Liblouis-LICENSE.txt": "GNU LESSER GENERAL PUBLIC LICENSE",
        "Sources/BrailleTranslation/Resources/Jieba-LICENSE.txt": "Copyright (c) 2013 Sun Junyi",
        "Sources/BrailleTranslation/Resources/Liblouis-NOTICES.txt": "The BRLTTY Team",
    }.items():
        require(text in (ROOT / filename).read_text(), f"Missing bundled notice: {filename}")
    project = (ROOT / "Debrailler.xcodeproj/project.pbxproj").read_text()
    check_artwork(paths, project)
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
