# Third-Party Notices

Debrailler iOS code is licensed under [MIT](LICENSE) (offline copy in [App/Resources/Debrailler-LICENSE.txt](App/Resources/Debrailler-LICENSE.txt)). Third-party libraries, pretrained model architectures, and training datasets keep their respective licenses.

## Vision Models (Apache-2.0)

All four on-device Core ML models are clean-room trained with zero Ultralytics or copyleft model lineage. Offline notice: [App/Resources/Models-NOTICES.txt](App/Resources/Models-NOTICES.txt).

- **OpenMMLab RTMDet-s** (`CSPNeXt-s` + `CSPNeXtPAFPN`, `rtmdet_s_8xb32-300e_coco`) — [open-mmlab/mmdetection](https://github.com/open-mmlab/mmdetection), Apache-2.0.
- **`timm` MobileNetV4-Conv-Medium** (`mobilenetv4_conv_medium.e500_r224_in1k`) — [huggingface/pytorch-image-models](https://github.com/huggingface/pytorch-image-models), Apache-2.0.

## Liblouis (LGPL-2.1-or-later)

Built from [Liblouis 3.39.0](https://github.com/liblouis/liblouis/tree/011cfb3b5868f9e0a63092d5cfa39b0caf57fe21) with 33 Braille translation tables (two German Grade 1 tables adapted for back-translation).

- Notices & license: [Liblouis-NOTICES.txt](Sources/BrailleTranslation/Resources/Liblouis-NOTICES.txt), [Liblouis-LICENSE.txt](Sources/BrailleTranslation/Resources/Liblouis-LICENSE.txt).
- Local changes & LGPL Section 6 rebuild instructions: [Vendor/Liblouis/README.md](Vendor/Liblouis/README.md).

## OpenCV & KleidiCV (Apache-2.0 / BSD-3 / zlib)

Linked via [`yeatse/opencv-spm` 5.0.0](https://github.com/yeatse/opencv-spm/tree/5.0.0) ([OpenCV 5.0.0](https://github.com/opencv/opencv/tree/5.0.0), Apache-2.0), including Arm KleidiCV 26.03 (Apache-2.0), zlib 1.3.2, SoftFloat, fdlibm, and BSD-3 legacy OpenCV components.

- Offline notices: [App/Resources/OpenCV-NOTICES.txt](App/Resources/OpenCV-NOTICES.txt), [App/Resources/OpenCV-LICENSE.txt](App/Resources/OpenCV-LICENSE.txt).

## Rust Runtime & Crates (MIT / Apache-2.0 / Unicode-3.0)

Covers `debrailler-core`'s locked iOS crate dependencies and the Rust 1.94.1 standard library (including `addr2line 0.25.1`, `gimli 0.32.3`, `object 0.37.3`, `rustc-demangle 0.1.26`, `memchr 2.8.3`, `serde`, `serde_json`, `itoa`, `zmij`, and Unicode data).

- Offline notices: [App/Resources/Rust-NOTICES.txt](App/Resources/Rust-NOTICES.txt).

## Optional Jieba Lexicon (MIT)

[Jieba](https://github.com/fxsjy/jieba) (Copyright © 2013 Sun Junyi, [MIT](Sources/BrailleTranslation/Resources/Jieba-LICENSE.txt)). Excluded by default; displayed in Credits only when a build bundles the optional Chinese lexicon.

## Training Dataset Credits

No dataset photos or annotations are bundled in the app:

- **Angelina Braille Images Dataset** — Ilya G. Ovodov, [CC-BY-4.0](https://github.com/IlyaOvodov/AngelinaDataset) ([ICCV 2021 paper](https://openaccess.thecvf.com/content/ICCV2021W/ACVR/papers/Ovodov_Optical_Braille_Recognition_Using_Object_Detection_Neural_Network_ICCVW_2021_paper.pdf)).
- **Double-Sided Braille Image Dataset (DSBI)** — Renqiang Li, Hong Liu, Xiangdong Wang, Yueliang Qian (ICT, CAS), [GitHub](https://github.com/yeluo1994/DSBI) ([paper](https://arxiv.org/pdf/1811.10893)).
- **Natural-Scene Signs Dataset** — Audited CC-BY-4.0 Roboflow datasets and Wikimedia Commons (CC0 / PD / CC-BY / CC-BY-SA) documented in [`debrailler-dataset`](https://github.com/debrailler/debrailler-dataset).
