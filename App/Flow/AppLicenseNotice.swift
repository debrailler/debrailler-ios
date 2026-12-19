import Foundation

/// Offline notices shipped in the app target. Translation notices live in the Swift package.
enum AppLicenseNotice: String, CaseIterable, Identifiable {
    case debrailler
    case models
    case opencv
    case rust

    var id: String { rawValue }

    var title: String {
        switch self {
        case .debrailler: "Debrailler · MIT"
        case .models: "Models · Apache-2.0"
        case .opencv: "OpenCV"
        case .rust: "Rust"
        }
    }

    var subtitle: String {
        switch self {
        case .debrailler: "MIT License"
        case .models: "OpenMMLab RTMDet-s · timm MobileNetV4"
        case .opencv: "Apache-2.0 · KleidiCV · zlib · BSD-3"
        case .rust: "MIT / Apache-2.0 · Unicode-3.0"
        }
    }

    private var resources: [String] {
        switch self {
        case .debrailler: ["Debrailler-LICENSE"]
        case .models: ["Models-NOTICES", "OpenCV-LICENSE"]
        case .opencv: ["OpenCV-NOTICES", "OpenCV-LICENSE"]
        case .rust: ["Rust-NOTICES"]
        }
    }

    func licenseText(in bundle: Bundle = .main) -> String? {
        var sections: [String] = []
        for name in resources {
            guard let url = bundle.url(forResource: name, withExtension: "txt"),
                  let text = try? String(contentsOf: url, encoding: .utf8),
                  !text.isEmpty else { return nil }
            sections.append(text)
        }
        return sections.joined(separator: "\n\n")
    }
}
