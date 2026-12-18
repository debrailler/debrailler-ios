# Liblouis for iOS

The app builds Liblouis 3.39.0 from source using the same revision as the research decoder. The upstream archive has SHA-256 `83f431a336aa432cd8cfe7418f0283cb0c22c749bbc237d5ce276c95046ecdcc`. [Pinned source archive](https://codeload.github.com/liblouis/liblouis/tar.gz/011cfb3b5868f9e0a63092d5cfa39b0caf57fe21)

`liblouis/` contains the nine C sources from the upstream library's Makefile and its private header. The public header in `include/` comes from `liblouis.h.in` with `WIDECHAR_TYPE` set to `unsigned int`, matching upstream's `--enable-ucs4` build. The local `config.h` supplies the Darwin build settings.

One local change in `compileTranslationTable.c` lets the rule parser return before recursively opening an included table. This releases its large scratch buffers between includes so the bundled tables can load on a 512 KiB background thread stack in a Debug build.

The Swift package bundles unmodified copies of these tables and all recursive `include` dependencies from the pinned archive's `tables/` directory.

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

## German grade 1 patterns

The pinned archive lists `tables/de-g1-core-patterns.dic` in
`tables/Makefile.am`. Both German grade 1 tables include `de-g1-core.cti`,
which includes that dictionary. Its SHA-256 is
`1ba956bb9a0f2fbf68b5d46f3d29c8d6c9d13232450c21586662b79c6c0dde17`.
Upstream `tests/braille-specs/de-g1-dictionary.yaml` describes maketable
and a corpus of verified translations. The tests use a subset. The
generator in `tools/lou_maketable.d/lou_maketable.mk` writes the same
header as this file. The dictionary itself has no license header.
Confirm the exact inputs, regeneration recipe and coverage of the
generated patterns before distribution.
