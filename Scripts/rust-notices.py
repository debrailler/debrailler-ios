#!/usr/bin/env python3
"""Format the locked Core notices for the app's offline Credits screen."""
import argparse
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
COLLECTOR = ROOT.parent / "debrailler-core/Scripts/rust_notices.py"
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


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Compare with the bundled copy instead of printing")
    args = parser.parse_args()
    if not COLLECTOR.is_file():
        sys.exit("Use a sibling debrailler-core checkout containing Scripts/rust_notices.py")
    with tempfile.TemporaryDirectory() as work:
        output = Path(work) / "notices"
        result = subprocess.run([sys.executable, "-B", COLLECTOR, "--target", "aarch64-apple-ios",
                                 "--output", output])
        if result.returncode:
            sys.exit(result.returncode)
        text = format_notices(output / "licenses")
    if args.check:
        if BUNDLE.read_bytes() != text:
            sys.exit("Rust notices differ. Run without --check and review the diff before replacing the bundle.")
        print("The bundled Rust notices match Core's generated iOS notices.")
    else:
        sys.stdout.buffer.write(text)
