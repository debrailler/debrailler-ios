import BrailleTranslation
import SwiftUI

struct CreditsView: View {
    var body: some View {
        List {
            Section {
                Link(destination: URL(string: "https://github.com/IlyaOvodov/AngelinaDataset")!) {
                    credit("Angelina Braille Images Dataset", subtitle: "Ilya G. Ovodov")
                }
                .accessibilityIdentifier("creditAngelina")
                Link(destination: URL(string: "https://github.com/yeluo1994/DSBI")!) {
                    credit("Double-Sided Braille Image Dataset (DSBI)", subtitle: "Institute of Computing Technology, Chinese Academy of Sciences")
                }
                .accessibilityIdentifier("creditDSBI")
            } header: {
                Text("Datasets")
            }
            Section {
                NavigationLink {
                    LicenseNoticeView(notice: .liblouis)
                } label: {
                    credit("Liblouis", subtitle: "LGPL 2.1 or later")
                }
                .accessibilityIdentifier("creditLiblouis")
                NavigationLink("Open-source licenses") {
                    OpenSourceLicensesView()
                }
                .accessibilityIdentifier("openSourceLicenses")
            }
        }
        .navigationTitle("Credits")
        .navigationBarTitleDisplayMode(.inline)
        .tint(Paper.accent)
    }

    private func credit(_ name: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: name)
                .font(.body.weight(.medium))
            Text(verbatim: subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

private struct OpenSourceLicensesView: View {
    var body: some View {
        List {
            ForEach(TranslationLicenseNotice.bundled) { notice in
                NavigationLink {
                    LicenseNoticeView(notice: notice)
                } label: {
                    Text(verbatim: notice.title)
                }
                .accessibilityIdentifier("license-\(notice.rawValue)")
            }
            ForEach(AppLicenseNotice.allCases) { notice in
                NavigationLink {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            if let text = notice.licenseText() {
                                Text(verbatim: text)
                                    .accessibilityIdentifier("licenseText")
                            } else {
                                Text("License text unavailable.")
                            }
                        }
                        .font(.body)
                        .textSelection(.enabled)
                        .frame(maxWidth: 620, alignment: .leading)
                        .padding(24)
                        .frame(maxWidth: .infinity)
                    }
                    .navigationTitle(Text(verbatim: notice.title))
                    .navigationBarTitleDisplayMode(.inline)
                } label: {
                    Text(verbatim: notice.title)
                }
                .accessibilityIdentifier("license-\(notice.rawValue)")
            }
        }
        .navigationTitle("Open-source licenses")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct LicenseNoticeView: View {
    let notice: TranslationLicenseNotice

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if notice == .liblouis {
                    Text("Debrailler uses Liblouis for Braille translation. Liblouis and its use are covered by the GNU Lesser General Public License, version 2.1 or later.")
                    if let credits = notice.copyrightNotices {
                        Text(verbatim: credits)
                    }
                }
                if let text = notice.licenseText {
                    Text(verbatim: text)
                        .accessibilityIdentifier("licenseText")
                } else {
                    Text("License text unavailable.")
                }
            }
            .font(.body)
            .textSelection(.enabled)
            .frame(maxWidth: 620, alignment: .leading)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(Text(verbatim: notice.title))
        .navigationBarTitleDisplayMode(.inline)
    }
}
