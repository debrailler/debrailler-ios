# Artwork sources

The project owner created the [app icon](../App/Assets.xcassets/AppIcon.appiconset/BrailleD.png) with ChatGPT Image 2.0. The [README thumbnail](../docs/images/icon.webp) is a resized copy.

The [document scanner](../docs/images/document.webp), [sign review](../docs/images/sign-review.webp) and [translation result](../docs/images/sign-result.webp) are iOS Simulator captures. The sign is a generated example spelling “library” in uncontracted English. Use fresh Simulator captures when updating these screens. Keep personal photos, test bundles and model files outside the repository.

[PaperArtwork](../App/Design/PaperArtwork.swift) draws the guide and scanner directly in SwiftUI. The lighting, camera, door plaque and translation drawings follow [Debrailler’s four website illustrations](https://github.com/debrailler/debrailler-site/tree/380e1a96890c854eecffa516c437109bab774b8f/site/assets/images). The document scanner uses the same page on a second sheet. The Braille reads “braille / a page / to read / today” on the page and “exit” on the plaque.
