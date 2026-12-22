import BrailleTranslation
import SwiftUI

struct CreditsView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                projectSection
                datasetsSection
                licensesSection
            }
            .frame(maxWidth: 540, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity)
        }
        .background(Paper.canvas.ignoresSafeArea())
        .foregroundStyle(Paper.ink)
        .navigationTitle("Credits")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(Paper.canvas, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .tint(Paper.accent)
    }

    private var projectSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            CreditSectionHeader("Project")
            VStack(spacing: 0) {
                Link(destination: URL(string: "https://github.com/debrailler")!) {
                    CreditRow(
                        icon: "chevron.left.forwardslash.chevron.right",
                        name: "Debrailler on GitHub",
                        subtitle: "MIT source · Apache-2.0 models",
                        trailing: "arrow.up.right"
                    )
                }
                .buttonStyle(CreditRowButtonStyle())
                .accessibilityIdentifier("creditGitHub")
            }
            .clipShape(.rect(cornerRadius: Paper.radius))
            .modifier(PaperPanel())
        }
    }

    private var datasetsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            CreditSectionHeader("Datasets")
            VStack(spacing: 0) {
                Link(destination: URL(string: "https://github.com/IlyaOvodov/AngelinaDataset")!) {
                    CreditRow(
                        icon: "book.closed",
                        name: "Angelina Braille Images Dataset",
                        subtitle: "Ilya G. Ovodov · CC BY 4.0",
                        trailing: "arrow.up.right"
                    )
                }
                .buttonStyle(CreditRowButtonStyle())
                .accessibilityIdentifier("creditAngelina")

                CreditRowDivider()

                Link(destination: URL(string: "https://github.com/yeluo1994/DSBI")!) {
                    CreditRow(
                        icon: "doc.plaintext",
                        name: "Double-Sided Braille Image Dataset (DSBI)",
                        subtitle: "Institute of Computing Technology, Chinese Academy of Sciences",
                        trailing: "arrow.up.right"
                    )
                }
                .buttonStyle(CreditRowButtonStyle())
                .accessibilityIdentifier("creditDSBI")

                CreditRowDivider()

                Link(destination: URL(string: "https://github.com/debrailler/debrailler-dataset")!) {
                    CreditRow(
                        icon: "signpost.right",
                        name: "Natural-Scene Signs Dataset",
                        subtitle: "Roboflow CC BY 4.0 · Wikimedia Commons",
                        trailing: "arrow.up.right"
                    )
                }
                .buttonStyle(CreditRowButtonStyle())
                .accessibilityIdentifier("creditSignsDataset")
            }
            .clipShape(.rect(cornerRadius: Paper.radius))
            .modifier(PaperPanel())
        }
    }

    private var licensesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            CreditSectionHeader("Licenses")
            VStack(spacing: 0) {
                NavigationLink {
                    OpenSourceLicensesView()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "doc.text")
                            .font(.body.weight(.medium))
                            .foregroundStyle(Paper.accent)
                            .frame(width: 24)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Open-source licenses")
                                .font(.body.weight(.medium))
                                .foregroundStyle(Paper.ink)
                            Text(verbatim: "Liblouis, Debrailler, Models, OpenCV, Rust")
                                .font(.subheadline)
                                .foregroundStyle(Paper.muted)
                        }
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Paper.muted.opacity(0.65))
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 13)
                    .frame(minHeight: 58)
                    .contentShape(Rectangle())
                }
                .buttonStyle(CreditRowButtonStyle())
                .accessibilityIdentifier("openSourceLicenses")
            }
            .clipShape(.rect(cornerRadius: Paper.radius))
            .modifier(PaperPanel())
        }
    }
}

private struct OpenSourceLicensesView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(spacing: 0) {
                    let translationNotices = TranslationLicenseNotice.bundled
                    ForEach(Array(translationNotices.enumerated()), id: \.element.id) { index, notice in
                        if index > 0 {
                            CreditRowDivider(leading: 16)
                        }
                        NavigationLink {
                            LicenseNoticeView(notice: notice)
                        } label: {
                            licenseLinkLabel(
                                title: notice.title,
                                subtitle: notice == .liblouis ? "LGPL 2.1 or later" : "MIT License"
                            )
                        }
                        .buttonStyle(CreditRowButtonStyle())
                        .accessibilityIdentifier("license-\(notice.rawValue)")
                    }
                    ForEach(AppLicenseNotice.allCases) { notice in
                        CreditRowDivider(leading: 16)
                        NavigationLink {
                            AppLicenseDetailView(notice: notice)
                        } label: {
                            licenseLinkLabel(title: notice.title, subtitle: notice.subtitle)
                        }
                        .buttonStyle(CreditRowButtonStyle())
                        .accessibilityIdentifier("license-\(notice.rawValue)")
                    }
                }
                .clipShape(.rect(cornerRadius: Paper.radius))
                .modifier(PaperPanel())
            }
            .frame(maxWidth: 540, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity)
        }
        .background(Paper.canvas.ignoresSafeArea())
        .foregroundStyle(Paper.ink)
        .navigationTitle("Open-source licenses")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(Paper.canvas, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }

    private func licenseLinkLabel(title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Paper.ink)
                Text(verbatim: subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Paper.muted)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Paper.muted.opacity(0.65))
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .frame(minHeight: 58)
        .contentShape(Rectangle())
    }
}

private struct AppLicenseDetailView: View {
    let notice: AppLicenseNotice

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if notice == .rust, let archive = Bundle.main.url(forResource: "Rust-Licenses", withExtension: "zip") {
                    ShareLink(item: archive) {
                        Label("Share full Rust notices (ZIP)", systemImage: "square.and.arrow.up")
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Paper.accent)
                    .accessibilityIdentifier("rustLicenseArchive")
                }
                if let text = notice.licenseText() {
                    Text(verbatim: text)
                        .accessibilityIdentifier("licenseText")
                } else {
                    Text("License text unavailable.")
                }
            }
            .font(.footnote)
            .foregroundStyle(Paper.ink)
            .textSelection(.enabled)
            .frame(maxWidth: 620, alignment: .leading)
            .padding(20)
            .modifier(PaperPanel())
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity)
        }
        .background(Paper.canvas.ignoresSafeArea())
        .navigationTitle(Text(verbatim: notice.title))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(Paper.canvas, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }
}

private struct LicenseNoticeView: View {
    let notice: TranslationLicenseNotice

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if notice == .liblouis {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Debrailler uses Liblouis for Braille translation. Liblouis and its use are covered by the GNU Lesser General Public License, version 2.1 or later.")
                            .font(.subheadline)
                            .foregroundStyle(Paper.ink)
                        Link(destination: URL(string: "https://github.com/debrailler/debrailler-ios/tree/main/Vendor/Liblouis")!) {
                            HStack(spacing: 6) {
                                Text("Source code & rebuild instructions")
                                    .font(.subheadline.weight(.medium))
                                Image(systemName: "arrow.up.right")
                                    .font(.caption.weight(.semibold))
                                    .accessibilityHidden(true)
                            }
                            .foregroundStyle(Paper.accent)
                        }
                        .accessibilityIdentifier("liblouisSourceLink")
                    }
                    .frame(maxWidth: 620, alignment: .leading)
                    .padding(16)
                    .modifier(PaperPanel())
                }

                VStack(alignment: .leading, spacing: 20) {
                    if notice == .liblouis, let credits = notice.copyrightNotices {
                        Text(verbatim: credits)
                    }
                    if let text = notice.licenseText {
                        Text(verbatim: text)
                            .accessibilityIdentifier("licenseText")
                    } else {
                        Text("License text unavailable.")
                    }
                }
                .font(.footnote)
                .foregroundStyle(Paper.ink)
                .textSelection(.enabled)
                .frame(maxWidth: 620, alignment: .leading)
                .padding(20)
                .modifier(PaperPanel())
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity)
        }
        .background(Paper.canvas.ignoresSafeArea())
        .navigationTitle(Text(verbatim: notice.title))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(Paper.canvas, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }
}

private struct CreditSectionHeader: View {
    let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) { self.title = title }

    var body: some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Paper.muted)
            .textCase(.uppercase)
            .tracking(0.4)
            .padding(.horizontal, 14)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct CreditRow: View {
    let icon: String
    let name: String
    let subtitle: String
    let trailing: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.body.weight(.medium))
                .foregroundStyle(Paper.accent)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: name)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Paper.ink)
                Text(verbatim: subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Paper.muted)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: trailing)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Paper.muted.opacity(0.65))
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .frame(minHeight: 58)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct CreditRowDivider: View {
    var leading: CGFloat = 52

    var body: some View {
        Rectangle()
            .fill(Paper.rule)
            .frame(height: 1)
            .padding(.leading, leading)
            .accessibilityHidden(true)
    }
}

private struct CreditRowButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Paper.wash : Color.clear)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
