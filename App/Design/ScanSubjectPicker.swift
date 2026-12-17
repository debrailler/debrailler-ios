import SwiftUI

struct ScanSubjectPicker: View {
    @Binding var selection: ScanSubject
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var fontSize: CGFloat = 15

    var body: some View {
        ViewThatFits(in: .horizontal) {
            if !typeSize.isAccessibilitySize {
                SubjectSegments(selection: $selection, locale: locale, fontSize: fontSize)
            }
            Menu {
                Picker("Scan subject", selection: $selection) {
                    ForEach(ScanSubject.allCases) { subject in
                        Text(subject.title(in: locale)).tag(subject)
                    }
                }
            } label: {
                HStack {
                    Text(selection.title(in: locale))
                    Image(systemName: "chevron.up.chevron.down").font(.caption)
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 50)
                .foregroundStyle(Paper.onAccent)
                .background(Paper.accent, in: Capsule())
            }
            .accessibilityLabel("Scan subject")
            .accessibilityValue(selection.title(in: locale))
        }
        .accessibilityIdentifier("scanSubjectPicker")
    }
}

extension ScanSubject {
    fileprivate func title(in locale: Locale) -> String {
        AppLocale.string(self == .document ? "Document / Book Page" : "Sign / Packaging", locale: locale)
    }
}

private struct SubjectSegments: UIViewRepresentable {
    @Binding var selection: ScanSubject
    let locale: Locale
    let fontSize: CGFloat

    func makeCoordinator() -> Coordinator { Coordinator(selection: $selection) }

    func makeUIView(context: Context) -> UISegmentedControl {
        let control = UISegmentedControl(items: ScanSubject.allCases.map { $0.title(in: locale) })
        control.apportionsSegmentWidthsByContent = true
        control.backgroundColor = UIColor(Paper.sheet)
        control.selectedSegmentTintColor = UIColor(Paper.accent)
        control.addTarget(context.coordinator, action: #selector(Coordinator.choose(_:)), for: .valueChanged)
        return control
    }

    func updateUIView(_ control: UISegmentedControl, context: Context) {
        context.coordinator.selection = $selection
        let font = UIFont.systemFont(ofSize: fontSize, weight: .semibold)
        if control.titleTextAttributes(for: .normal)?[.font] as? UIFont != font {
            control.setTitleTextAttributes([.font: font, .foregroundColor: UIColor(Paper.ink)], for: .normal)
            control.setTitleTextAttributes([.font: font, .foregroundColor: UIColor(Paper.onAccent)], for: .selected)
        }
        for (index, subject) in ScanSubject.allCases.enumerated() {
            let title = subject.title(in: locale)
            if control.titleForSegment(at: index) != title { control.setTitle(title, forSegmentAt: index) }
            if subject == selection && control.selectedSegmentIndex != index { control.selectedSegmentIndex = index }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UISegmentedControl, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? uiView.intrinsicContentSize.width, height: 50)
    }

    final class Coordinator: NSObject {
        var selection: Binding<ScanSubject>
        init(selection: Binding<ScanSubject>) { self.selection = selection }

        @objc func choose(_ control: UISegmentedControl) {
            let index = control.selectedSegmentIndex
            guard ScanSubject.allCases.indices.contains(index) else { return }
            selection.wrappedValue = ScanSubject.allCases[index]
        }
    }
}
