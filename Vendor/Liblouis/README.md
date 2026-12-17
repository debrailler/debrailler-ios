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
