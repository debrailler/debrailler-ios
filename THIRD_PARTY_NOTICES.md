# Third-party notices and release holds

This document identifies copied and linked components. It is not a statement
that a public App Store, model, or dataset release has been cleared.

## Liblouis

This app builds [Liblouis 3.39.0](https://github.com/liblouis/liblouis/tree/011cfb3b5868f9e0a63092d5cfa39b0caf57fe21)
and bundles 33 table files. Two German Grade 1 files are adapted for reading.
The forward pattern dictionary is omitted. The sources and tables retain their
copyright and warranty notices. See the [copyright summary](Sources/BrailleTranslation/Resources/Liblouis-NOTICES.txt),
[GNU LGPL 2.1 text](Sources/BrailleTranslation/Resources/Liblouis-LICENSE.txt)
and [modification/build notes](Vendor/Liblouis/README.md).
For a linked binary release, verify Section 6 compliance separately:
corresponding Liblouis source including changes, notices and a practical
permitted path to rebuild/relink with a modified library, together with the
actual distribution terms.

## App and Core

Settings → Credits → Open-source licenses includes the [AGPL-3.0-only text](App/Resources/Debrailler-LICENSE.txt)
for project-owned iOS and Core code. Keep it in sync with both LICENSE files.
Release-specific source and relink directions and model notices remain open.

## OpenCV

The application links the OpenCV XCFramework from
[`yeatse/opencv-spm` 5.0.0](https://github.com/yeatse/opencv-spm/tree/5.0.0),
fixed in `Package.resolved`. [OpenCV 5.0.0](https://github.com/opencv/opencv/tree/5.0.0)
and the Swift package carry Apache-2.0. See the [bundled license](App/Resources/OpenCV-LICENSE.txt).
[Component notices](App/Resources/OpenCV-NOTICES.txt) cover linked OpenCV
sources, including SoftFloat, fdlibm and Bayer conversion, plus Arm KleidiCV
and zlib. Identical conditions and disclaimers are printed once per group.
The pinned archive has no separate LICENSE or NOTICE files. Its iOS-arm64
slice reports libprotobuf 3.19.1, libjpeg-turbo 3.1.2-70, libwebp, libpng 1.6.57,
KleidiCV 26.03, zlib 1.3.2 and built-in flatbuffers 25.9.23, plus a built-in
Unicode font and DNN components. Reconcile what actually links into the
distribution binary and preserve the applicable dependency notices before
public distribution. This component list is not the final notice inventory.

## Rust

[Offline notices](App/Resources/Rust-NOTICES.txt) use Core's locked iOS crate
texts and the Rust 1.94.1 toolchain's COPYRIGHT-library.html, COPYRIGHT.html
and Unicode-3.0.txt. Check the actual toolchain, inline code and final link
map on each release. For addr2line 0.25.1, the [Rust library lockfile](https://github.com/rust-lang/rust/blob/e408947bfd200af42db322daf0fadfe7e26d3bd1/library/Cargo.lock#L5-L9)
pins the [crate](https://static.crates.io/crates/addr2line/addr2line-0.25.1.crate)
to SHA-256 `1b5d307320b3181d6d7954e663bd7c774a838b8220fe0593c86d9fb09f498b4b`.
The app includes the [MIT notice](https://github.com/gimli-rs/addr2line/blob/f02db009deb9b441818afa49cb1b17453c1e4243/LICENSE-MIT)
from that archive, sharing the identical permission and warranty text.

## Optional Jieba dictionary data

[Jieba](https://github.com/fxsjy/jieba), copyright © 2013 Sun Junyi, [MIT](Sources/BrailleTranslation/Resources/Jieba-LICENSE.txt).
The generated dictionary blob is not part of this source-only candidate.
Record the exact dictionary source revisions, pronunciations source and
generator before including the blob. The app does not show Jieba as a required
credit when the optional data is absent.

## Research dataset citations

- [Angelina Braille Images Dataset](https://github.com/IlyaOvodov/AngelinaDataset),
  Ilya G. Ovodov. [ICCV 2021 paper](https://openaccess.thecvf.com/content/ICCV2021W/ACVR/papers/Ovodov_Optical_Braille_Recognition_Using_Object_Detection_Neural_Network_ICCVW_2021_paper.pdf).
- [Double-Sided Braille Image Dataset](https://github.com/yeluo1994/DSBI),
  Renqiang Li, Hong Liu, Xiangdong Wang, Yueliang Qian, Institute of Computing
  Technology, Chinese Academy of Sciences. [Paper](https://arxiv.org/pdf/1811.10893).
  The initial arXiv version and dataset README spell Wang/Qian as Wan/Qiang;
  this notice uses the updated paper PDF.

These acknowledgments do not grant rights to republish photos, annotations,
test passages, or trained weights. Nothing from either dataset is bundled
here. Final model notices, including the precise sign training-photo and other
source attributions where applicable, belong with the authorized model release,
rather than being represented as a mandatory list on the main Credits screen.
