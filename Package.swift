// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PageRectification",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "PageRectification", targets: ["PageRectification"]),
        .library(name: "NaturalSceneCore", targets: ["NaturalSceneCore"]),
        .library(name: "BrailleTranslation", targets: ["BrailleTranslation"])
    ],
    targets: [
        .target(name: "PageRectification", resources: [.copy("Resources/reader-settings.json")]),
        .target(name: "NaturalSceneCore"),
        .testTarget(name: "NaturalSceneCoreTests", dependencies: ["NaturalSceneCore", "PageRectification"]),
        .testTarget(name: "PageRectificationTests", dependencies: ["PageRectification"]),
        .target(name: "CLouis", path: "Vendor/Liblouis/liblouis"),
        .target(
            name: "BrailleTranslation",
            dependencies: ["CLouis"],
            resources: [
                .copy("Resources/Tables"),
                .copy("Resources/Chinese"),
                .copy("Resources/Liblouis-LICENSE.txt"),
                .copy("Resources/Liblouis-NOTICES.txt"),
                .copy("Resources/Jieba-LICENSE.txt")
            ]
        ),
        .testTarget(name: "BrailleTranslationTests", dependencies: ["BrailleTranslation"])
    ]
)
