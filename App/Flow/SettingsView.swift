import BrailleTranslation
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                appearanceSection
                recognitionSection
                informationSection
            }
            .frame(maxWidth: 540, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity)
        }
        .background(Paper.canvas.ignoresSafeArea())
        .foregroundStyle(Paper.ink)
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(Paper.canvas, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("Appearance")
            VStack(spacing: 0) {
                themeRow
                rowDivider
                languageRow
            }
            .clipShape(.rect(cornerRadius: Paper.radius))
            .modifier(PaperPanel())
        }
    }

    private var recognitionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("Recognition")
            VStack(spacing: 0) {
                brailleCodeRow
                rowDivider
                pageTypeRow
            }
            .clipShape(.rect(cornerRadius: Paper.radius))
            .modifier(PaperPanel())

            Text("Applied first to every new scan. You can still change the page type before scanning or switch the Braille code on any result.")
                .font(.footnote)
                .foregroundStyle(Paper.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14)
        }
    }

    private var informationSection: some View {
        VStack(spacing: 0) {
            Link(destination: URL(string: "https://debrailler.heyimjenya.dev/privacy/")!) {
                informationRow("Privacy Policy", icon: "hand.raised")
            }
            .accessibilityIdentifier("privacyPolicyLink")
            rowDivider
            Link(destination: URL(string: "https://debrailler.heyimjenya.dev/support/")!) {
                informationRow("Support", icon: "questionmark.circle")
            }
            .accessibilityIdentifier("supportLink")
            rowDivider
            NavigationLink {
                CreditsView()
            } label: {
                informationRow("Credits", icon: "info.circle", external: false)
            }
            .accessibilityIdentifier("creditsRow")
        }
        .buttonStyle(SettingsRowButtonStyle())
        .clipShape(.rect(cornerRadius: Paper.radius))
        .modifier(PaperPanel())
    }

    private func informationRow(_ title: LocalizedStringKey, icon: String, external: Bool = true) -> some View {
        HStack(spacing: 12) {
            rowIcon(icon)
            Text(title)
                .font(.body.weight(.medium))
                .foregroundStyle(Paper.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: external ? "arrow.up.right" : "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Paper.muted.opacity(0.65))
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .frame(minHeight: 58)
        .contentShape(Rectangle())
    }

    private var themeRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                rowIcon("circle.lefthalf.filled")
                Text("Theme")
                    .font(.body.weight(.medium))
                    .foregroundStyle(Paper.ink)
                if typeSize.isAccessibilitySize {
                    Spacer(minLength: 8)
                }
            }
            if typeSize.isAccessibilitySize {
                Picker("Theme", selection: $settings.theme) {
                    ForEach(AppTheme.allCases) { theme in
                        Text(theme.localizedLabel(locale: locale)).tag(theme)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .frame(minHeight: 44, alignment: .leading)
                .accessibilityLabel("Theme")
                .accessibilityIdentifier("themePicker")
            } else {
                Picker("Theme", selection: $settings.theme) {
                    ForEach(AppTheme.allCases) { theme in
                        Text(theme.localizedLabel(locale: locale)).tag(theme)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel("Theme")
                .accessibilityIdentifier("themePicker")
            }
        }
        .padding(16)
        .sensoryFeedback(.selection, trigger: settings.theme)
    }

    private var languageRow: some View {
        NavigationLink {
            LanguagePickerView()
        } label: {
            HStack(spacing: 12) {
                rowIcon("globe")
                VStack(alignment: .leading, spacing: 3) {
                    Text("Interface language")
                        .font(.body.weight(.medium))
                        .foregroundStyle(Paper.ink)
                    Text(settings.language.displayName(in: locale))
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
        .buttonStyle(SettingsRowButtonStyle())
        .accessibilityIdentifier("interfaceLanguageRow")
    }

    private var brailleCodeRow: some View {
        NavigationLink {
            BrailleCodePickerView()
        } label: {
            HStack(spacing: 12) {
                rowIcon("character.book.closed")
                VStack(alignment: .leading, spacing: 3) {
                    Text("Default Braille code")
                        .font(.body.weight(.medium))
                        .foregroundStyle(Paper.ink)
                    Text(settings.defaultBrailleTable.localizedLabel(locale: locale))
                        .font(.subheadline)
                        .foregroundStyle(Paper.muted)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                        .minimumScaleFactor(0.75)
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
        .buttonStyle(SettingsRowButtonStyle())
        .accessibilityLabel("Default Braille code")
        .accessibilityValue(settings.defaultBrailleTable.localizedLabel(locale: locale))
        .accessibilityIdentifier("defaultBrailleCodeRow")
    }

    private var pageTypeRow: some View {
        Menu {
            Picker(selection: $settings.defaultPageSide) {
                ForEach(PageSideMode.allCases) { mode in
                    Text(mode.localizedLabel(locale: locale)).tag(mode)
                }
            } label: {
                EmptyView()
            }
        } label: {
            HStack(spacing: 12) {
                rowIcon("doc.on.doc")
                VStack(alignment: .leading, spacing: 3) {
                    Text("Default page type")
                        .font(.body.weight(.medium))
                        .foregroundStyle(Paper.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(settings.defaultPageSide.localizedLabel(locale: locale))
                        .font(.subheadline)
                        .foregroundStyle(Paper.muted)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Paper.muted.opacity(0.65))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .frame(minHeight: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(SettingsRowButtonStyle())
        .accessibilityIdentifier("defaultPageTypeRow")
        .sensoryFeedback(.selection, trigger: settings.defaultPageSide)
    }

    private func sectionHeader(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Paper.muted)
            .textCase(.uppercase)
            .tracking(0.4)
            .padding(.horizontal, 14)
            .accessibilityAddTraits(.isHeader)
    }

    private func rowIcon(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.body.weight(.medium))
            .foregroundStyle(Paper.accent)
            .frame(width: 24)
            .accessibilityHidden(true)
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(Paper.rule)
            .frame(height: 1)
            .padding(.leading, 52)
            .accessibilityHidden(true)
    }
}

private struct BrailleCodePickerView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.locale) private var locale

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(BrailleLanguage.allCases, id: \.self) { language in
                    Text(language.localizedLabel(locale: locale))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Paper.muted)
                        .padding(.horizontal, 14)
                        .accessibilityAddTraits(.isHeader)
                    VStack(spacing: 0) {
                        ForEach(Array(language.tables.enumerated()), id: \.element) { index, table in
                            if index > 0 {
                                Rectangle()
                                    .fill(Paper.rule)
                                    .frame(height: 1)
                                    .padding(.leading, 16)
                                    .accessibilityHidden(true)
                            }
                            let selected = settings.defaultBrailleTable == table
                            Button {
                                settings.defaultBrailleTable = table
                            } label: {
                                HStack(spacing: 12) {
                                    Text(table.optionLabel(locale: locale))
                                        .font(.body)
                                        .foregroundStyle(Paper.ink)
                                        .multilineTextAlignment(.leading)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    if selected {
                                        Image(systemName: "checkmark")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(Paper.accent)
                                            .accessibilityHidden(true)
                                    }
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 14)
                                .frame(minHeight: 52)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(SettingsRowButtonStyle())
                            .accessibilityLabel(table.localizedLabel(locale: locale))
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            .accessibilityIdentifier("brailleCodeOption_\(table.rawValue)")
                        }
                    }
                    .clipShape(.rect(cornerRadius: Paper.radius))
                    .modifier(PaperPanel())
                }

                Text("Applied first to every new translation. You can still switch the Braille code on any result.")
                    .font(.footnote)
                    .foregroundStyle(Paper.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
            }
            .frame(maxWidth: 540, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity)
        }
        .background(Paper.canvas.ignoresSafeArea())
        .foregroundStyle(Paper.ink)
        .navigationTitle("Default Braille code")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(Paper.canvas, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .sensoryFeedback(.selection, trigger: settings.defaultBrailleTable)
    }
}

private struct LanguagePickerView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.locale) private var locale

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(spacing: 0) {
                    ForEach(Array(AppLanguage.allCases.enumerated()), id: \.element) { index, language in
                        if index > 0 {
                            Rectangle()
                                .fill(Paper.rule)
                                .frame(height: 1)
                                .padding(.leading, 16)
                                .accessibilityHidden(true)
                        }
                        let selected = settings.language == language
                        Button {
                            settings.language = language
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(language.displayName(in: locale))
                                        .font(.body)
                                        .foregroundStyle(Paper.ink)
                                    if let subtitle = language.localizedSubtitle(in: locale) {
                                        Text(subtitle)
                                            .font(.footnote)
                                            .foregroundStyle(Paper.muted)
                                    }
                                }
                                Spacer(minLength: 8)
                                if selected {
                                    Image(systemName: "checkmark")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Paper.accent)
                                        .accessibilityHidden(true)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                            .frame(minHeight: 54)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(SettingsRowButtonStyle())
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("languageOption_\(language.rawValue)")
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
        .navigationTitle("Interface language")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(Paper.canvas, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .sensoryFeedback(.selection, trigger: settings.language)
    }
}

private struct SettingsRowButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Paper.wash : Color.clear)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
