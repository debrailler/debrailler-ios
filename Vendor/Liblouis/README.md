# Liblouis for iOS

Debrailler builds [Liblouis 3.39.0](https://github.com/liblouis/liblouis/tree/011cfb3b5868f9e0a63092d5cfa39b0caf57fe21) from source (upstream archive SHA-256 `83f431a336aa432cd8cfe7418f0283cb0c22c749bbc237d5ce276c95046ecdcc`, licensed under [LGPL-2.1-or-later](../../Sources/BrailleTranslation/Resources/Liblouis-LICENSE.txt)).

## Bundled Sources & Local Changes

- `liblouis/`: The nine upstream C library sources and private header (`WIDECHAR_TYPE = unsigned int`, matching `--enable-ucs4`).
- `compileTranslationTable.c`: Releases temporary rule-parser scratch buffers before recursively opening included tables so table loading fits within iOS's 512 KiB background thread stack.
- **Tables (33 files):**
  - Russian: `ru-litbrl.ctb`
  - English: `en-ueb-g1.ctb`, `en-ueb-g2.ctb`
  - German: `de-g0-detailed.utb`, `de-g1-detailed.ctb` (adapted on 2026-12-18 for back-translation only; omits the forward pattern dictionary while retaining upstream notices)
  - French: `fr-bfu-comp6.utb`, `fr-bfu-g2.ctb`
  - Spanish: `es-g1.ctb`

## Rebuilding with a Modified Liblouis (LGPL Section 6)

1. Clone `debrailler-ios` and `debrailler-core` side by side (see [README.md](../../README.md)).
2. Modify `Vendor/Liblouis/liblouis/` or `Sources/BrailleTranslation/Resources/Tables/` while preserving the C ABI and UCS-4 width, noting your changes and date in modified files.
3. Run tests and rebuild:
   ```sh
   swift test --filter BrailleTranslationTests
   xcodebuild -project Debrailler.xcodeproj -scheme Debrailler \
     -configuration Debug -destination 'generic/platform=iOS Simulator' \
     CODE_SIGNING_ALLOWED=NO ARCHS=arm64 ONLY_ACTIVE_ARCH=YES build
   ```

Debug builds work without model binaries; use a clean derived data directory if modifying bundled tables.
