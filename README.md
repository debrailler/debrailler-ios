# Debrailler for iOS

Source-only release candidate. Debrailler reads embossed Braille on pages, signs
and packaging on-device. In this candidate, recognition reports that its model
is unavailable until you supply a matching, authorized local Core ML package.
The candidate deliberately excludes model binaries, personal and legacy test
media, signing material, and the optional Chinese dictionary.

## App icon

The project owner reports creating [BrailleD.png](App/Assets.xcassets/AppIcon.appiconset/BrailleD.png)
with ChatGPT Image 2.0. The app uses the original opaque 1024 × 1024 image
unchanged. This records the owner's account of its origin. It makes no
claim of exclusive rights or App Store approval.

## Open the project

Place the reviewed iOS and Core snapshots side by side:

```text
debrailler-ios/
debrailler-core/
```

Open `Debrailler.xcodeproj` with Xcode 16 or newer. The project requires iOS 17+
and resolves OpenCV through the pinned `opencv-spm` 5.0.0 package. Install
Rust/Cargo and the Rust target appropriate for the device or simulator:

```sh
rustup target add aarch64-apple-ios aarch64-apple-ios-sim
# Intel simulator only: rustup target add x86_64-apple-ios
```

The Xcode build compiles the C++ native sources from Core through thin includes
and links Core's Rust C ABI archive. The app uses the sibling
`DebraillerInference` Swift package for the document reader bridge and Core ML
tensor handling. The app still handles camera, review, image preparation,
translation, and signs presentation. No model or training checkout is needed to
test Settings and Credits with the debug mock reader.

On Apple Silicon, build the iOS Simulator app for arm64 without signing:

```sh
xcodebuild -project Debrailler.xcodeproj -scheme Debrailler -showdestinations
xcodebuild -project Debrailler.xcodeproj -scheme Debrailler \
  -configuration Debug -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO ARCHS=arm64 ONLY_ACTIVE_ARCH=YES build
```

For device use, select your own development team locally. No build searches
neighboring research folders for models. For local Debug use, explicitly set
`DEBRAILLER_MODEL_ROOT` to a permitted directory with the layout named by
`Sources/PageRectification/Resources/reader-settings.json`, or set
`DEBRAILLER_HYBRID_PACKAGE` / `DEBRAILLER_NATURAL_{STAGE1,FACTORIZED,HYBRID}_PACKAGE`
for individual packages. Without models, local Debug still builds the mock
and shows that live recognition is unavailable.

Every non-Debug build, including a plain Release `build`, and any archive or
install runs the strict Core release verifier before compiling model packages.
`DEBRAILLER_DISTRIBUTION_BUILD=1` can make local Debug strict too; setting it
to `0` never turns off a required gate. Strict builds need all authorized model
packages supplied explicitly. A local smoke build does not clear a pending
model or private research checkpoint.

### OpenCV resources

The pinned SwiftPM archive stays unchanged. Its Xcode 15 compatibility patch
sets the static framework's `MinimumOSVersion` to `100.0`. Xcode strips the
archive when embedding resources and creates an empty stub targeting the app's
deployment version. The app prepares a separate copy with that version before
the standard Embed Frameworks phase. It keeps OpenCV's own privacy manifest
and leaves signing to Xcode.

Only OpenCV currently needs this handling. The app target disables automatic
embedding of static binary package frameworks, so check the resources and
privacy manifests of any new static SDK. Re-audit the hashes and layout in
`Scripts/prepare-opencv.py` on any package update. Test the resolved artifact
with `python3 Scripts/test-prepare-opencv.py /path/to/opencv2.xcframework`.

Before distribution, verify the signed archive's OpenCV stub and both
deployment versions, compare the two privacy manifests, and run Xcode
validation. Recheck the Rust backtrace file metadata path against the actual
executable and link map. These checks remain open for the distribution build.

## Checks

On Linux with Cargo, C++17 and OpenCV 5 development metadata:

```sh
./Scripts/build-printed-linux.sh /tmp/debrailler-printed.so --test
# Optional: needs Swift for Linux.
./Scripts/test-printed-settings-linux.sh /tmp/debrailler-printed.so
python3 Scripts/check-source-candidate.py
python3 Scripts/test-stage-models.py
```

The Xcode UI test `CreditsUITests` exercises Settings → Credits, both dataset
links, and the locally bundled library notices. It does not open a website.
Use only cleared test fixtures; model and device replay tests that require
local inputs are opt-in. The app's acceptance checklist includes a narrow phone
at large text size, VoiceOver link names, a manual still on an ungated partial
page, retry/orientation, and one offline model-backed scan after distribution
rights are cleared.

## Notices

Settings → Credits shows Liblouis and links to Angelina and DSBI. Settings →
Credits → Open-source licenses contains the offline notices. This source
candidate leaves out the unverified Chinese lexicon; selecting Simplified
Chinese visibly uses Pinyin as a fallback. The Jieba MIT notice is preserved in
the optional resource lane and is shown when its dictionary is bundled.
See [third-party notices and release holds](THIRD_PARTY_NOTICES.md).

Project-owned source is licensed under [AGPL-3.0-only](LICENSE). Dependencies,
vendor code and resources keep their own terms as listed in the notices.
