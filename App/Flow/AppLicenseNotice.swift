import Foundation

/// Offline notices shipped in the app target. Translation notices live in the Swift package.
enum AppLicenseNotice: String, CaseIterable, Identifiable {
    case opencv
    case rust
    case debrailler

    var id: String { rawValue }

    var title: String {
        switch self {
        case .opencv: "OpenCV"
        case .rust: "Rust"
        case .debrailler: "Debrailler · AGPL-3.0-only"
        }
    }

    private var resources: [String] {
        switch self {
        case .opencv: ["OpenCV-NOTICES", "OpenCV-LICENSE"]
        case .rust: ["Rust-NOTICES"]
        case .debrailler: ["Debrailler-LICENSE"]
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
