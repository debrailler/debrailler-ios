import BrailleTranslation
import SwiftUI

struct PageTextView: View {
    let transcript: String

    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var table: BrailleTable
    @State private var translation: (table: BrailleTable, text: String?)?
    @State private var suggestion: BrailleTable?
    @State private var showingRaw = false
    @State private var copied: Output?

    private enum Output { case print, braille }

    init(transcript: String, defaultTable: BrailleTable = .russian) {
        self.transcript = transcript
        _table = State(initialValue: defaultTable)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Print translation")
                .font(.title.bold())
                .accessibilityAddTraits(.isHeader)

            Menu {
                ForEach(BrailleLanguage.allCases, id: \.self) { language in
                    if language.tables.count == 1, let only = language.tables.first {
                        tableOption(only)
                    } else {
                        Menu(language.localizedLabel(locale: locale)) {
                            ForEach(language.tables, id: \.self) { tableOption($0) }
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    BrailleCodeLabel(title: "Braille code", table: table)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(Paper.accent)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .modifier(PaperPanel())
            .accessibilityIdentifier("brailleCode")
            .accessibilityLabel("Braille code")
            .accessibilityValue(table.localizedLabel(locale: locale))

            if let suggestion, suggestion != table, translation?.table == table {
                suggestionButton(suggestion)
            }

            VStack(alignment: .leading, spacing: 16) {
                if let translation, translation.table == table {
                    if let text = translation.text {
                        textRows(text, output: .print)
                    } else {
                        Text("Translation unavailable. Open Raw Braille to read the recognized cells.")
                            .foregroundStyle(Paper.muted)
                    }
                } else {
                    ProgressView("Translating…")
                        .frame(minHeight: 72)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .modifier(PaperPanel())

            VStack(alignment: .leading, spacing: 0) {
                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                        showingRaw.toggle()
                    }
                } label: {
                    HStack {
                        Label("Raw Braille", systemImage: "circle.grid.2x2")
                            .font(.headline)
                        Spacer(minLength: 8)
                        Image(systemName: showingRaw ? "chevron.up" : "chevron.down")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Paper.accent)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 56)
                    .padding(.horizontal, 16)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(showingRaw ? LocalizedStringKey("Expanded") : LocalizedStringKey("Collapsed"))
                if showingRaw {
                    VStack(alignment: .leading, spacing: 16) {
                        Rectangle().fill(Paper.rule).frame(height: 1).accessibilityHidden(true)
                        textRows(transcript, output: .braille)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 14)
                    .transition(.opacity)
                }
            }
            .modifier(PaperPanel())
        }
        .task(id: table) { [table] in
            suggestion = nil
            let text = try? await BrailleTranslator.shared.translate(transcript, using: table)
            guard !Task.isCancelled else { return }
            translation = (table, text)
            let candidate = await BrailleTableSuggestion.suggest(for: transcript, current: table)
            guard !Task.isCancelled else { return }
            suggestion = candidate
        }
        .onChange(of: table) { _, _ in
            if copied == .print { copied = nil }
        }
    }

    private func suggestionButton(_ suggested: BrailleTable) -> some View {
        let name = suggested.localizedLabel(locale: locale)
        let target = suggested.language == table.language ? name : suggested.language.localizedLabel(locale: locale)
        return Button {
            table = suggested
        } label: {
            ViewThatFits(in: .horizontal) {
                Text("Detected \(target) · Switch")
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Paper.wash, in: .rect(cornerRadius: Paper.radius))
                Text("Use \(target)").font(.footnote.weight(.semibold))
                Text("Switch code").minimumScaleFactor(0.8)
            }
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Paper.accent)
        .accessibilityLabel(Text("Detected \(name) · Switch"))
        .accessibilityIdentifier("suggestedBrailleCode")
    }

    private func tableOption(_ option: BrailleTable) -> some View {
        Button {
            table = option
        } label: {
            if option == table {
                Label(option.optionLabel(locale: locale), systemImage: "checkmark")
            } else {
                Text(option.optionLabel(locale: locale))
            }
        }
        .accessibilityAddTraits(option == table ? .isSelected : [])
    }

    @ViewBuilder private func textRows(_ text: String, output: Output) -> some View {
        let isRaw = output == .braille
        Text(verbatim: text)
            .font(isRaw ? .title3.monospaced() : .custom("Georgia", size: 22, relativeTo: .title3))
            .lineSpacing(isRaw ? 3 : 5)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier(isRaw ? "rawOutput" : "translatedOutput")

        ViewThatFits(in: .horizontal) {
            HStack(spacing: 18) { textActions(text, output: output) }
            VStack(alignment: .leading, spacing: 2) { textActions(text, output: output) }
        }
        .foregroundStyle(Paper.accent)
        .font(.subheadline.weight(.semibold))
    }

    @ViewBuilder private func textActions(_ text: String, output: Output) -> some View {
        let isRaw = output == .braille
        Button {
            UIPasteboard.general.string = text
            copied = output
            UIAccessibility.post(notification: .announcement,
                                 argument: AppLocale.string(isRaw ? "Braille copied" : "Text copied", locale: locale))
        } label: {
            let title: LocalizedStringKey = copied == output
                ? "Copied"
                : (isRaw ? "Copy Braille" : "Copy text")
            Label(title, systemImage: copied == output ? "checkmark" : "doc.on.doc")
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        ShareLink(item: text) {
            Label(isRaw ? LocalizedStringKey("Share Braille") : LocalizedStringKey("Share text"),
                  systemImage: "square.and.arrow.up")
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
