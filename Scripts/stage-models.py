"""Xcode build phase. Stage Core ML packages; qualify any distribution build first."""
from __future__ import annotations

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


APP_ROOT = Path(__file__).resolve().parents[1]
SETTINGS = APP_ROOT / "Sources/PageRectification/Resources/reader-settings.json"


def distribution_build(env):
    explicit = env.get("DEBRAILLER_DISTRIBUTION_BUILD", "0")
    if explicit not in {"0", "1"}:
        raise ValueError("DEBRAILLER_DISTRIBUTION_BUILD must be 0 or 1")
    action = env.get("ACTION", "").strip().lower()
    configuration = env.get("CONFIGURATION", "").strip().lower()
    deploying = any(env.get(key, "").strip().lower() == "yes"
                    for key in ("DEPLOYMENT_LOCATION", "DEPLOYMENT_POSTPROCESSING"))
    # Xcode can produce a distributable product with ACTION=build. Only a
    # recognized local Debug action may skip the release verifier.
    return explicit == "1" or configuration != "debug" or deploying or action not in {
        "build", "test", "build-for-testing", "analyze"
    }


def model_paths(env):
    # Never discover packages in a neighboring research checkout, even for Debug.
    root = env.get("DEBRAILLER_MODEL_ROOT")
    data = Path(root) if root else None
    selected = json.loads(SETTINGS.read_text(encoding="utf-8"))
    printed = selected["printed_model"]["package"]
    natural = selected["natural_scene"]["models"]

    def select(role, name, filename, variable):
        override = env.get(variable)
        package = Path(override) if override else (data / filename if data is not None else None)
        return role, name, package, bool(override)

    packages = [select("printed", "Hybrid", printed, "DEBRAILLER_HYBRID_PACKAGE")]
    for key in ("stage1", "factorized", "hybrid"):
        path = natural[f"{key}_package"]
        packages.append(select(key, Path(path).stem, path, f"DEBRAILLER_NATURAL_{key.upper()}_PACKAGE"))
    return packages


def gate_command(env):
    core = Path(env.get("DEBRAILLER_CORE_ROOT") or APP_ROOT.parent / "debrailler-core")
    verifier = core / "tools/verify_model_release.py"
    if not verifier.is_file():
        raise ValueError("distribution requires the model release verifier from the pinned Debrailler Core checkout")
    return [sys.executable, str(verifier), "--surface", "ios", "--settings", str(SETTINGS)]


def compile_available(env, work, packages, staged, *, strict):
    for role, name, package, override in packages:
        if package is not None and package.is_dir():
            output = Path(work) / role
            output.mkdir()
            subprocess.run(
                ["xcrun", "coremlc", "compile", str(package), str(output), "--platform", "iOS",
                 "--deployment-target", env["IPHONEOS_DEPLOYMENT_TARGET"]],
                check=True,
            )
            (output / (package.stem + ".mlmodelc")).rename(staged / (name + ".mlmodelc"))
        elif strict or override or (package is not None and package.exists()):
            raise ValueError(f"{role}: expected a Core ML package directory")
        else:
            print(f"note: {role} has no available explicit model; this reader will report model unavailable.")


def snapshot_packages(packages, directory):
    snapshots = []
    for role, name, package, _ in packages:
        if package is None or package.is_symlink() or not package.is_dir():
            raise ValueError(f"{role}: model package missing or symlinked")
        snapshot = directory / role / package.name
        # The verifier rejects preserved symlinks before coremlc can read them.
        shutil.copytree(package, snapshot, symlinks=True)
        snapshots.append((role, name, snapshot, True))
    return snapshots


def main():
    env = os.environ
    strict = distribution_build(env)
    if strict:
        command = gate_command(env)
        # A hold must fail before reading package bytes or changing existing stage outputs.
        subprocess.run(command + ["--preflight"], check=True)

    packages = model_paths(env)
    missing = [role for role, _, package, _ in packages if package is None]
    if strict and missing:
        raise ValueError("Distribution requires an explicit model root or package paths; missing: " + ", ".join(missing))
    destination = Path(env["TARGET_BUILD_DIR"]) / env["UNLOCALIZED_RESOURCES_FOLDER_PATH"] / "Models"
    destination.parent.mkdir(parents=True, exist_ok=True)
    # An incomplete build never installs a partially compiled Models directory.
    with tempfile.TemporaryDirectory(dir=destination.parent) as temp:
        work = Path(temp)
        staged = work / "Models"
        staged.mkdir()
        if strict:
            # Verify the exact private build snapshot that coremlc will read, not
            # just a mutable path in a neighboring data directory.
            packages = snapshot_packages(packages, work / "snapshot")
            arguments = [arg for role, _, path, _ in packages for arg in ("--package", f"{role}={path}")]
            subprocess.run(command + arguments, check=True)
        compile_available(env, work, packages, staged, strict=strict)

        previous = work / "previous"
        if destination.exists():
            destination.rename(previous)
        try:
            staged.rename(destination)
        except OSError:
            if previous.exists():
                previous.rename(destination)
            raise


if __name__ == "__main__":
    main()
