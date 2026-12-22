#!/usr/bin/env python3
"""Format the locked Core notices for the app's offline Credits screen."""
import argparse
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
CORE = Path(os.environ.get("DEBRAILLER_CORE_ROOT", ROOT.parent / "debrailler-core"))
COLLECTOR = CORE / "Scripts/rust_notices.py"
BUNDLE = ROOT / "App/Resources/Rust-NOTICES.txt"


def format_notices(licenses):
    # The collector checks the toolchain and the upstream license texts. The
    # iOS backtrace attribution below was reviewed for this Rust stdlib only.
    stdlib = licenses / "rust-stdlib"
    if not (stdlib / "rust-1.94.1-supplement.txt").is_file():
        sys.exit("Review iOS standard library credits for this Rust toolchain")

    shared = ("zmij", "itoa", "serde_core", "serde_json", "serde")
    build_only = {"serde_derive", "proc-macro2", "quote", "syn", "unicode-ident"}
    crates = list((licenses / "rust-ios").iterdir())
    packages = {path.name.rsplit("-", 1)[0]: path for path in crates}
    if len(packages) != len(crates) or set(packages) != set(shared) | build_only | {"memchr"}:
        sys.exit("Review the iOS runtime and build dependencies before updating Credits")
    mit = {(packages[name] / "LICENSE-MIT").read_bytes() for name in shared}
    if len(mit) != 1:
        sys.exit("The iOS dependencies no longer share one MIT text")

    def label(name):
        return packages[name].name.replace("-", " ", 1)

    names = ", ".join(map(label, shared[:-1])) + " and " + label(shared[-1])
    header = f"""Rust standard library 1.94.1
Revision e408947bfd200af42db322daf0fadfe7e26d3bd1
Copyright The Rust Project Developers (https://thanks.rust-lang.org)
Backtrace · Copyright 2014 Alex Crichton and The Rust Project Developers
Apache-2.0 OR MIT, with separate notices for third-party components and Unicode data.

Backtrace dependencies include addr2line 0.25.1, object 0.37.3, gimli 0.32.3 and rustc-demangle 0.1.26.

MIT license notices

{names}

gimli 0.32.3
Copyright (c) 2015 The Rust Project Developers

object 0.37.3
Copyright (c) 2015 The Gimli Developers

rustc-demangle 0.1.26
Copyright (c) 2014 Alex Crichton

addr2line 0.25.1
Copyright (c) 2016-2018 The gimli Developers

"""
    return b"".join([header.encode(), mit.pop(), f"\n{label('memchr')}\n\n".encode(),
                     (packages["memchr"] / "LICENSE-MIT").read_bytes(), b"\nRust core Unicode data\n\n",
                     (stdlib / "licenses/Unicode-3.0.txt").read_bytes()])


def collect(target):
    with tempfile.TemporaryDirectory() as work:
        output = Path(work) / "notices"
        result = subprocess.run([sys.executable, "-B", COLLECTOR, "--target", target, "--output", output])
        if result.returncode:
            sys.exit(result.returncode)
        licenses = output / "licenses"
        files = {file.relative_to(licenses).as_posix(): file.read_bytes()
                 for file in sorted(licenses.rglob("*")) if file.is_file()}
        return format_notices(licenses), files


def archive_notices(destination):
    # Match Core's decoder targets. A universal simulator build must cover both slices.
    targets = {("iphoneos", "arm64"): "aarch64-apple-ios",
               ("iphonesimulator", "arm64"): "aarch64-apple-ios-sim",
               ("iphonesimulator", "x86_64"): "x86_64-apple-ios"}
    files = {}
    for arch in os.environ["ARCHS"].split():
        target = targets[os.environ["PLATFORM_NAME"], arch]
        summary, notices = collect(target)
        if summary != BUNDLE.read_bytes():
            sys.exit("Review the Rust notice summary before building. Run Scripts/rust-notices.py to compare.")
        if files and files != notices:
            sys.exit("Review differences in the Rust notices across simulator architectures")
        files = notices
    if not files:
        sys.exit("No Rust notices collected")
    destination.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=destination.parent) as work:
        output = Path(work) / destination.name
        with zipfile.ZipFile(output, "w") as archive:
            for name, data in files.items():
                archive.writestr(zipfile.ZipInfo(name), data, compress_type=zipfile.ZIP_DEFLATED)
        output.replace(destination)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--check", action="store_true", help="Compare the device summary with the bundled copy")
    mode.add_argument("--archive", type=Path, help="Package all original notices for the Xcode build")
    args = parser.parse_args()
    if not COLLECTOR.is_file():
        sys.exit("Use a sibling debrailler-core checkout containing Scripts/rust_notices.py")
    if args.archive:
        archive_notices(args.archive)
    else:
        text, _ = collect("aarch64-apple-ios")
        if args.check:
            if BUNDLE.read_bytes() != text:
                sys.exit("Rust notices differ. Run without --check and review the diff before replacing the bundle.")
            print("The bundled Rust summary matches Core's generated iOS notices.")
        else:
            sys.stdout.buffer.write(text)
