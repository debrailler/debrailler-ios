# Liblouis for iOS

The app builds Liblouis 3.39.0 from source using the same revision as the research decoder. The upstream archive has SHA-256 `83f431a336aa432cd8cfe7418f0283cb0c22c749bbc237d5ce276c95046ecdcc`. [Pinned source archive](https://codeload.github.com/liblouis/liblouis/tar.gz/011cfb3b5868f9e0a63092d5cfa39b0caf57fe21)

`liblouis/` contains the nine C sources from the upstream library's Makefile and its private header. The public header in `include/` comes from `liblouis.h.in` with `WIDECHAR_TYPE` set to `unsigned int`, matching upstream's `--enable-ucs4` build. The local `config.h` supplies the Darwin build settings.

One local change in `compileTranslationTable.c` lets the rule parser return before recursively opening an included table. This releases its large scratch buffers between includes so the bundled tables can load on a 512 KiB background thread stack in a Debug build.

The Swift package bundles these tables and their recursive `include` dependencies from the pinned archive's `tables/` directory.

| Language | Back-translation tables |
| --- | --- |
| Russian | `ru-litbrl.ctb` |
| English | `en-ueb-g1.ctb`, `en-ueb-g2.ctb` |
| German | `de-g0-detailed.utb` (Basisschrift), `de-g1-detailed.ctb` (Vollschrift) |
| French | `fr-bfu-comp6.utb` (intégral), `fr-bfu-g2.ctb` (abrégé) |
| Spanish | `es-g1.ctb` |

The Spanish table assigns dots 235 to both `¡` and `!`, and dots 26 to both `¿` and `?`. The upstream back-translation renders `!` and `?` in both positions.

The upstream library license (`COPYING.LESSER`) ships alongside those tables. [Bundled license](../../Sources/BrailleTranslation/Resources/Liblouis-LICENSE.txt)

## Rebuilding with a modified library

Keep the sibling Core tree and pinned dependencies described in the
[app build instructions](../../README.md). In a fresh source copy, edit
`liblouis/` here or the [bundled tables](../../Sources/BrailleTranslation/Resources/Tables).
Preserve the C interface and the UCS-4 configuration. Record the change
and date in each modified library file. From the app root, run

```sh
swift test --filter BrailleTranslationTests
xcodebuild -project Debrailler.xcodeproj -scheme Debrailler \
  -configuration Debug -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO ARCHS=arm64 ONLY_ACTIVE_ARCH=YES build
```

The Swift package compiles CLouis from these sources and Xcode links it
into the app. A local Debug rebuild works without models. Release and
install actions still require the verified model inputs.

## German Grade 1 back-translation

On 2026-12-18 Debrailler adapted two files under LGPL 2.1 or later.
The [detailed root](../../Sources/BrailleTranslation/Resources/Tables/de-g1-detailed.ctb)
now declares backward direction. The [core](../../Sources/BrailleTranslation/Resources/Tables/de-g1-core.cti)
keeps the original eight contraction readings and the section-sign rule.
The root keeps the apostrophe rules. Both files retain the upstream notices.
The other 31 table files are unchanged.

The [reader](../../Sources/BrailleTranslation/BrailleTranslator.swift) calls
`lou_backTranslate` for both German options. The [upstream Grade 1 core](https://github.com/liblouis/liblouis/blob/011cfb3b5868f9e0a63092d5cfa39b0caf57fe21/tables/de-g1-core.cti)
uses a pattern dictionary to constrain forward contractions. This version
omits that dictionary, its include, the virtual dots and the forward rules.
It does not support producing German Grade 1 Braille from print.
Use the upstream tables for separate forward translation work.

For a clean rebuild, use a fresh derived data directory so an old copy of
the pattern dictionary cannot remain in the resource bundle. Confirm that
all 33 table files match the source and that no extra table files are present.
