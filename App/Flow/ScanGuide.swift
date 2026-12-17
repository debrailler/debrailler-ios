import SwiftUI

struct ScanGuide: View {
    let replay: Bool
    let onFinish: () -> Void

    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step: Step = .lighting
    @State private var forward = true

    private enum Step: Int, CaseIterable {
        case lighting, framing, sign, translation

        var artwork: PaperArtwork.Subject {
            switch self {
            case .lighting: .lighting
            case .framing: .framing
            case .sign: .sign
            case .translation: .translation
            }
        }

        var titleKey: String.LocalizationValue {
            switch self {
            case .lighting: "Set up the page"
            case .framing: "Frame all four corners"
            case .sign: "Scan a sign or package"
            case .translation: "Check your translation"
            }
        }

        var detail: LocalizedStringKey {
            switch self {
            case .lighting: "Lay the sheet flat on a darker surface. Shine a lamp from the top edge so the raised dots cast small shadows."
            case .framing: "Keep your phone parallel to the sheet. Frame all four corners and hold still for auto capture, or tap the shutter at any time."
            case .sign: "Face the Braille straight on and hold your phone parallel to the dots. Move closer until they look sharp, then tap the shutter."
            case .translation: "Check that the dots are sharp, then translate. Choose the Braille code that matches the text. You can copy or share the result."
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ZStack(alignment: .top) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        PaperArtwork(subject: step.artwork)
                        VStack(alignment: .leading, spacing: 12) {
                            Text(AppLocale.string(step.titleKey, locale: locale))
                                .font(.largeTitle.bold())
                                .accessibilityAddTraits(.isHeader)
                            Text(step.detail)
                                .font(.body)
                                .foregroundStyle(Paper.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: 460, alignment: .leading)
                    .padding(.horizontal, 24)
                    .padding(.top, 22)
                    .padding(.bottom, 24)
                    .frame(maxWidth: .infinity)
                }
                .id(step)
                .transition(transition)
            }
            .clipped()
            footer
        }
        .background(Paper.canvas.ignoresSafeArea())
        .foregroundStyle(Paper.ink)
        .tint(Paper.accent)
        .onChange(of: step) { _, value in
            AccessibilityNotification.Announcement(AppLocale.string(value.titleKey, locale: locale)).post()
        }
    }

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                dismissLabel.hidden()
                    .overlay(alignment: .leading) { leadingControl }
                Spacer(minLength: 8)
                headerTitle
                Spacer(minLength: 8)
                dismissButton
            }
            VStack(spacing: 4) {
                HStack {
                    leadingControl
                    Spacer(minLength: 8)
                    dismissButton
                }
                headerTitle
            }
        }
        .frame(maxWidth: 460)
        .padding(.horizontal, 24)
        .padding(.vertical, 6)
    }

    private var headerTitle: some View {
        Text("Scan guide")
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var leadingControl: some View {
        if step == .lighting {
            BrailleMark()
                .frame(minWidth: 44, minHeight: 44, alignment: .leading)
        } else {
            Button {
                move(-1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.headline)
                    .frame(minWidth: 44, minHeight: 44)
                    .background(Paper.wash, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Previous step")
        }
    }

    private var dismissLabel: some View {
        Text(replay ? LocalizedStringKey("Close") : LocalizedStringKey("Skip"))
            .font(.subheadline.weight(.semibold))
            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
    }

    private var dismissButton: some View {
        Button(action: onFinish) { dismissLabel }
    }

    private var footer: some View {
        VStack(spacing: 16) {
            HStack(spacing: 6) {
                ForEach(Step.allCases, id: \.self) { item in
                    Capsule()
                        .fill(item.rawValue <= step.rawValue ? Paper.accent : Paper.rule)
                        .frame(height: 3)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Guide progress")
            .accessibilityValue(LocalizedStringKey("Step \(step.rawValue + 1) of \(Step.allCases.count)"))

            Button {
                if step == .translation { onFinish() } else { move(1) }
            } label: {
                HStack {
                    Text(step == .translation ? (replay ? LocalizedStringKey("Done") : LocalizedStringKey("Start scanning")) : LocalizedStringKey("Next"))
                    Image(systemName: step == .translation && replay ? "checkmark" : "arrow.right")
                        .font(.subheadline.weight(.semibold))
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(PaperActionStyle())
        }
        .frame(maxWidth: 460)
        .padding(.horizontal, 24)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity)
    }

    private var transition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        let distance: CGFloat = forward ? 18 : -18
        return .asymmetric(insertion: .offset(x: distance, y: 0).combined(with: .opacity),
                           removal: .offset(x: -distance, y: 0).combined(with: .opacity))
    }

    private func move(_ direction: Int) {
        guard let next = Step(rawValue: step.rawValue + direction) else { return }
        forward = direction > 0
        withAnimation(.easeOut(duration: 0.22)) { step = next }
    }
}
