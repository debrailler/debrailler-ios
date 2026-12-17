import Foundation

/// Makes the exact release notices available without network access.
public enum TranslationLicenseNotice: String, CaseIterable, Identifiable {
    case liblouis
    case jieba

    /// The optional dictionary notice is visible only in builds that ship its data.
    public static var bundled: [Self] {
        BrailleTranslator.hasHanziLexicon ? [.liblouis, .jieba] : [.liblouis]
    }

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .liblouis: "Liblouis"
        case .jieba: "Jieba"
        }
    }

    public var licenseText: String? {
        readResource(title + "-LICENSE")
    }

    public var copyrightNotices: String? {
        guard self == .liblouis else { return nil }
        return readResource("Liblouis-NOTICES")
    }

    private func readResource(_ filename: String) -> String? {
        guard let url = Bundle.module.url(forResource: filename, withExtension: "txt") else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }
}
