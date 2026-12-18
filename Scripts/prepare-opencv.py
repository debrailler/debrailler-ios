"""Prepare the pinned static OpenCV slice for Xcode's Embed Frameworks phase."""
import hashlib
import os
from pathlib import Path
import plistlib
import re
import shutil
import sys
import tempfile

# Unmodified slices from yeatse/opencv-spm 5.0.0, revision
# 106fd4aab9a0a83d46d3700b2dc3e2d6e6c93364. Re-audit any package change.
ARCHIVES = {
    "iphoneos": "f625b5ee12d0448ec286095c62bb27141f2dbd5f3781375031c1cb6178004dbb",
    "iphonesimulator": "e390e5ca6468ec21b5719e318ae111193b9328da661b682e1e2d083fdf4463a4",
}
INFO = "19b217b72a6db931a0eab68942773e2568e02eb9842fd0580e745095f574cc8e"
PRIVACY = "95d0d3491c823e4faf2b3a8cf44dd2eff734787e5a19c468b0ea75b45302855b"


def check(path, expected):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    if digest.hexdigest() != expected:
        raise ValueError(f"Unreviewed OpenCV input: {path.name}")


def prepare(src, dst, platform, deployment):
    if platform not in ARCHIVES or not re.fullmatch(r"[0-9]+(?:\.[0-9]+){0,2}", deployment):
        raise ValueError("Expected an iOS device or simulator deployment target")
    # Minimum OS versions recorded in the pinned arm64 archive members.
    minimum = 14 if platform == "iphonesimulator" else 12
    if int(deployment.split(".")[0]) < minimum:
        raise ValueError(f"OpenCV requires {platform} {minimum} or later")
    expected = {"Headers", "Modules", "Info.plist", "PrivacyInfo.xcprivacy", "opencv2"}
    if {p.name for p in src.iterdir()} != expected or any(p.is_symlink() for p in src.iterdir()):
        raise ValueError("Unexpected static framework layout or additional resources")
    if (src.resolve() == dst.resolve() or dst.is_symlink() or dst.name != "opencv2.framework"
            or dst.parent.name != "OpenCVEmbed"):
        raise ValueError("Expected a separate derived framework")
    dst.mkdir(parents=True, exist_ok=True)
    resources = {"Info.plist", "PrivacyInfo.xcprivacy", "opencv2"}
    if any(p.name not in resources or p.is_symlink() for p in dst.iterdir()):
        raise ValueError("Unexpected content in derived framework")
    with tempfile.TemporaryDirectory(dir=dst.parent) as temp:
        work = Path(temp)
        for name, digest in (("Info.plist", INFO), ("PrivacyInfo.xcprivacy", PRIVACY),
                             ("opencv2", ARCHIVES[platform])):
            shutil.copyfile(src / name, work / name)
            check(work / name, digest)
        # Xcode removes this static archive and generates its own stub at the
        # app deployment target. Align only the derived plist with that stub.
        info = work / "Info.plist"
        metadata = plistlib.loads(info.read_bytes())
        metadata["MinimumOSVersion"] = deployment
        info.write_bytes(plistlib.dumps(metadata, sort_keys=False))
        for name in sorted(resources):
            (work / name).replace(dst / name)
    print(f"note: OpenCV 5.0.0 resources for {platform} {deployment}")


if __name__ == "__main__":
    try:
        if os.environ.get("REMOVE_STATIC_EXECUTABLES_FROM_EMBEDDED_BUNDLES") != "YES":
            raise ValueError("Xcode must strip static executables during embedding")
        prepare(Path(os.environ["SCRIPT_INPUT_FILE_0"]), Path(os.environ["SCRIPT_OUTPUT_FILE_0"]),
                os.environ["PLATFORM_NAME"], os.environ["IPHONEOS_DEPLOYMENT_TARGET"])
    except (OSError, KeyError, ValueError) as error:
        sys.exit(f"error: {error}")
