<p align="center">
  <a href="App/Assets.xcassets/AppIcon.appiconset/BrailleD.png">
    <img src="docs/images/icon.webp" alt="Debrailler app icon, the Braille letter d in blue on cream paper" width="96" height="96">
  </a>
</p>
<h1 align="center">Debrailler for iOS</h1>
<p align="center">
  <strong>Read embossed Braille from a photo.</strong><br>
  Turn a page, sign, or label into text you can copy and share. Works offline on iOS 17+.
</p>

<p align="center">
  <a href="#build-for-simulator">Build</a> &nbsp;·&nbsp;
  <a href="#add-the-models">Models</a> &nbsp;·&nbsp;
  <a href="#verification">Checks</a> &nbsp;·&nbsp;
  <a href="#license-and-credits">License</a>
</p>

<p align="center">
  &nbsp;<img src="docs/images/document.webp" width="252" alt="Document scanner with a Braille page illustration, camera and photo import buttons, and Single-sided selected.">&nbsp;
  &nbsp;<img src="docs/images/sign-review.webp" width="252" alt="Sign review in dark mode. A generated Library sign shows seven Braille cells above the Inspect photo and Translate sign buttons.">&nbsp;
</p>

<p align="center">
  <em><a href="docs/images/sign-result.webp">See the example translation in print and Braille.</a></em>
</p>

## Read a page or sign

- **Document / Book Page** — Include the whole sheet in the frame. Check the corners, orientation, and page type before translating.
- **Sign / Packaging** — Face the label straight on. Keep all the raised dots in view and check that they’re sharp before translating.

The seven cells on the sign, ⠇⠊⠃⠗⠁⠗⠽, spell **library** in uncontracted English. Expand **Raw Braille** to compare the cells with the print text. You can copy or share either version and change the Braille code without rescanning.

Debrailler uses FP16 Core ML models optimized for the Apple Neural Engine, the C++ and Rust page decoder in [Debrailler Core](https://github.com/debrailler/debrailler-core), and Liblouis for translation. It supports English, French, German, Russian, Spanish, and Chinese Braille. Simplified Chinese falls back to Pinyin unless you bundle the optional Jieba dictionary.

## Build for Simulator

Clone [debrailler-core](https://github.com/debrailler/debrailler-core) beside this repository. Use [the tested Core revision](https://github.com/debrailler/debrailler-core/tree/f67b567a60414d3c4077d3c14d0a7d609d023ea9) or a compatible checkout with `Scripts/rust_notices.py`. Run the commands below from `debrailler-ios`.

```text
projects/
├── debrailler-core/
└── debrailler-ios/
```

On macOS, install Xcode 16 or later with the iOS 17 SDK or newer, Python 3.9+, and stable Rust 1.94.1. Xcode resolves the pinned `opencv-spm` package for OpenCV 5.0.0 automatically.

```sh
export RUSTUP_TOOLCHAIN=1.94.1
rustup target add aarch64-apple-ios aarch64-apple-ios-sim
```

For an unsigned Debug build on Apple silicon, run the command below. On an Intel Mac, run `rustup target add x86_64-apple-ios` and use `ARCHS=x86_64`.

```sh
xcodebuild -project Debrailler.xcodeproj -scheme Debrailler \
  -configuration Debug -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO ARCHS=arm64 ONLY_ACTIVE_ARCH=YES build
```

You can explore the scanner, Settings, Credits, and mock tests without models. To run the app interactively, open `Debrailler.xcodeproj`, select the **Debrailler** scheme and an iPhone simulator, then choose **Run**. Live recognition reports that the model is unavailable until you add the packages below.

## Add the models

The four Core ML packages are distributed separately. Download or export the versions listed in the [Core model catalog](https://github.com/debrailler/debrailler-core/blob/main/models/README.md) into one directory.

| Reader | Package | Individual build setting |
| --- | --- | --- |
| Document · page reader | `HybridBraille.mlpackage` | `DEBRAILLER_HYBRID_PACKAGE` |
| Signs · region detector | `NaturalStage1.mlpackage` | `DEBRAILLER_NATURAL_STAGE1_PACKAGE` |
| Signs · cell reader | `NaturalStage2Factorized.mlpackage` | `DEBRAILLER_NATURAL_FACTORIZED_PACKAGE` |
| Signs · verifier | `NaturalStage2Hybrid.mlpackage` | `DEBRAILLER_NATURAL_HYBRID_PACKAGE` |

Add `DEBRAILLER_MODEL_ROOT=/path/to/models` to the build command before `build`, or use the individual settings above to point to specific packages. Run the verifier to check the packages against the iOS settings and Core’s release receipts.

```sh
python3 ../debrailler-core/tools/verify_model_release.py --surface ios \
  --settings Sources/PageRectification/Resources/reader-settings.json \
  --models-root /path/to/models
```

Release builds, archives, and builds with `DEBRAILLER_DISTRIBUTION_BUILD=1` verify each package’s SHA-256 tree hash and receipt before `coremlc` compiles the models.

## Verification

Run the source, model staging, and Core compatibility checks on macOS or Linux.

```sh
python3 Scripts/check-source-candidate.py
python3 Scripts/test-stage-models.py
python3 ../debrailler-core/Scripts/check-app-contract.py Sources/PageRectification/Resources/reader-settings.json
```

The source check examines Git-tracked files, including staged additions. It checks for private data, signing material and unsafe paths. Document new artwork in [artwork sources](docs/artwork.md) and review the images for personal information.

Xcode runs Core’s notice collector for each Rust target and bundles the full original files as `Rust-Licenses.zip`. Open **Settings → Credits → Open-source licenses → Rust** to read the summary or save the ZIP offline. To check the [summary](App/Resources/Rust-NOTICES.txt) separately, run

```sh
RUSTUP_TOOLCHAIN=1.94.1 python3 Scripts/rust-notices.py --check
```

Omit `--check` to print the proposed summary for review. With the locked dependencies cached, set `CARGO_NET_OFFLINE=true` for offline builds and checks.

The Linux decoder test requires C++17, Rust, and the OpenCV 5 development headers.

```sh
./Scripts/build-printed-linux.sh /tmp/debrailler-printed.so --test
```

On macOS, [prepare-opencv.py](Scripts/prepare-opencv.py) replaces the static framework’s placeholder `MinimumOSVersion` of `100.0` with the iOS deployment target and preserves its privacy manifest. Run this test against Xcode’s resolved framework.

```sh
python3 Scripts/test-prepare-opencv.py /path/to/opencv2.xcframework
```

## License and credits

The iOS code uses the [MIT License](LICENSE). The four clean-room models use [Apache-2.0](App/Resources/Models-NOTICES.txt). Liblouis (LGPL-2.1 or later), OpenCV (Apache-2.0 and component licenses), and Rust (MIT or Apache-2.0) retain their own terms.

See [third-party notices](THIRD_PARTY_NOTICES.md) and [Liblouis rebuild instructions](Vendor/Liblouis/README.md), or open **Settings → Credits → Open-source licenses** in the app.

See [artwork sources](docs/artwork.md) for the icon and simulator captures.
