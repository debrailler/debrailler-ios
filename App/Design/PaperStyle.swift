import BrailleTranslation
import SwiftUI

enum Paper {
    private static let lightAccent: UInt32 = 0x36516F
    private static let darkAccent: UInt32 = 0xB7CBE1

    static let canvas = adaptive(0xF5F1E8, 0x20221F)
    static let sheet = adaptive(0xFFFCF5, 0x292C27)
    static let wash = adaptive(0xEBE4D5, 0x343830)
    static let ink = adaptive(0x282D27, 0xF2ECDE)
    static let muted = adaptive(0x5C6055, 0xBDBEB0)
    static let rule = adaptive(0xD7CDBB, 0x4D5146)
    static let accent = adaptive(lightAccent, darkAccent)
    static let accentOnLight = color(lightAccent)
    static let accentOnDark = color(darkAccent)
    static let onAccent = adaptive(0xFFFCF5, 0x203149)
    static let radius: CGFloat = 18
    static let panelRadius: CGFloat = 24

    static func color(_ hex: UInt32) -> Color {
        Color(uiColor: uiColor(hex))
    }

    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            uiColor(traits.userInterfaceStyle == .dark ? dark : light)
        })
    }

    private static func uiColor(_ hex: UInt32) -> UIColor {
        UIColor(red: Double((hex >> 16) & 255) / 255,
                green: Double((hex >> 8) & 255) / 255,
                blue: Double(hex & 255) / 255, alpha: 1)
    }
}

struct PaperActionStyle: ButtonStyle {
    var primary = true

    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .foregroundStyle(primary ? Paper.onAccent : Paper.ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(primary ? Paper.accent : Paper.sheet, in: .rect(cornerRadius: Paper.radius))
            .overlay {
                if !primary {
                    RoundedRectangle(cornerRadius: Paper.radius).strokeBorder(Paper.rule)
                }
            }
            .opacity(enabled ? (configuration.isPressed ? 0.82 : 1) : 0.48)
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.13), value: configuration.isPressed)
    }
}

struct PaperPanel: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Paper.sheet, in: .rect(cornerRadius: Paper.radius))
            .overlay {
                RoundedRectangle(cornerRadius: Paper.radius)
                    .strokeBorder(Paper.rule)
                    .allowsHitTesting(false)
            }
    }
}

struct PaperMenuLabel: View {
    let title: LocalizedStringKey
    let systemImage: String
    let value: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                caption
                Spacer(minLength: 12)
                selection
            }
            VStack(alignment: .leading, spacing: 4) {
                caption
                selection
            }
        }
        .multilineTextAlignment(.leading)
        .padding(.vertical, 8)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var caption: some View {
        Label(title, systemImage: systemImage)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Paper.muted)
    }

    private var selection: some View {
        HStack(spacing: 5) {
            Text(value)
                .fixedSize(horizontal: false, vertical: true)
            Image(systemName: "chevron.up.chevron.down")
                .font(.caption.weight(.semibold))
        }
        .font(.subheadline)
        .foregroundStyle(Paper.accent)
    }
}

/// Keep the selected variant visible before spending width on its caption.
struct BrailleCodeLabel: View {
    @Environment(\.locale) private var locale
    let title: LocalizedStringKey
    let table: BrailleTable

    var body: some View {
        let name = table.localizedLabel(locale: locale)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                Label(title, systemImage: "character.book.closed")
                    .foregroundStyle(Paper.muted)
                Spacer(minLength: 0)
                Text(name)
            }
            Label(name, systemImage: "character.book.closed")
            Text(name)
            Text(name).font(.footnote)
            Text(table.language.localizedLabel(locale: locale))
                .minimumScaleFactor(0.8)
        }
        .font(.subheadline.weight(.medium))
        .frame(maxWidth: .infinity, alignment: .leading)
        .lineLimit(1)
    }
}

struct BrailleMark: View {
    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<2, id: \.self) { column in
                VStack(spacing: 3) {
                    ForEach(0..<3, id: \.self) { row in
                        Circle()
                            .fill(row == 0 || (column == 1 && row == 1) ? Paper.accentOnLight : Paper.color(0xD4C5A7))
                            .frame(width: 6, height: 6)
                    }
                }
            }
        }
        .frame(width: 34, height: 34)
        .background(Paper.color(0xF5EBD6), in: .rect(cornerRadius: 8))
        .accessibilityHidden(true)
    }
}
