import SwiftUI

enum CaptureCue: Equatable, CaseIterable {
    case frame, corners, align, focus, light, lightDirection, ready
    case signFocus, signReady

    init(_ frame: CameraDisplay, subject: ScanSubject = .document) {
        let checks = frame.checks
        if subject == .sign { self = checks.sharp ? .signReady : .signFocus }
        else if !checks.framed { self = frame.quad == nil ? .frame : .corners }
        else if !checks.aligned { self = .align }
        else if !checks.sharp { self = .focus }
        else if !checks.lightOK { self = checks.lighting == .bottom ? .lightDirection : .light }
        else { self = .ready }
    }

    var titleKey: String.LocalizationValue {
        switch self {
        case .frame: "Find the page"
        case .corners: "Show all four corners"
        case .align: "Face the page squarely"
        case .focus, .signFocus: "Hold still to focus"
        case .light: "Light from the top"
        case .lightDirection: "Move the lamp to the top"
        case .ready: "Hold still for capture"
        case .signReady: "Take the photo"
        }
    }

    var detailKey: String.LocalizationValue {
        switch self {
        case .frame: "Lay the sheet flat on a contrasting surface. Fit the whole sheet inside the guide."
        case .corners: "Move the phone back until all four corners fit inside the guide."
        case .align: "Tilt the phone until its back is parallel to the sheet."
        case .focus: "Brace your hands and pause while the camera focuses on the raised dots."
        case .light: "Aim a lamp across the sheet from its top edge, where you start reading."
        case .lightDirection: "Light is coming from the bottom. Move the lamp to the edge where you start reading."
        case .ready: "The camera will take the photo automatically."
        case .signFocus, .signReady:
            "Face the dots straight on. Keep your phone parallel and close enough to see the dots clearly."
        }
    }

    func title(locale: Locale = AppLocale.current) -> String {
        AppLocale.string(titleKey, locale: locale)
    }

    func detail(locale: Locale = AppLocale.current) -> String {
        AppLocale.string(detailKey, locale: locale)
    }

    var signCue: Bool { self == .signFocus || self == .signReady }

    fileprivate var completed: Int {
        switch self {
        case .frame, .corners, .signFocus, .signReady: 0
        case .align: 1
        case .focus: 2
        case .light, .lightDirection: 3
        case .ready: 4
        }
    }
}

struct CaptureCoaching: View, Equatable {
    let cue: CaptureCue
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.cue == rhs.cue }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            if !cue.signCue {
                documentSteps
            }
            ZStack(alignment: .topLeading) {
                // Reserve room for the longest cue at the current Dynamic Type size.
                ForEach(CaptureCue.allCases.filter { $0.signCue == cue.signCue }, id: \.self) { item in
                    message(item).hidden().accessibilityHidden(true)
                }
                message(cue)
                    .contentTransition(.opacity)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("captureGuidance")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var documentSteps: some View {
        if typeSize.isAccessibilitySize {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    step(.frame)
                    step(.align)
                }
                HStack(spacing: 8) {
                    step(.focus)
                    step(.light)
                }
            }
        } else {
            HStack(spacing: 8) {
                ForEach(Step.allCases, id: \.self) { step($0) }
            }
        }
    }

    private func message(_ cue: CaptureCue) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(cue.title(locale: locale))
                .font(.title2.bold())
                .foregroundStyle(Paper.ink)
                .accessibilityAddTraits(.isHeader)
            Text(cue.detail(locale: locale))
                .font(.subheadline)
                .foregroundStyle(Paper.muted)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func step(_ step: Step) -> some View {
        let passed = step.rawValue < cue.completed
        let current = step.rawValue == cue.completed
        let label = step.title(locale: locale)
        return VStack(alignment: .leading, spacing: 6) {
            Capsule()
                .fill(passed || current ? Paper.accent : Paper.rule)
                .frame(height: 2)
                .accessibilityHidden(true)
            Label(label, systemImage: passed ? "checkmark.circle.fill" : step.icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(current ? Paper.ink : (passed ? Paper.accent : Paper.muted))
                .labelStyle(.titleAndIcon)
                .minimumScaleFactor(0.8)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(passed ? LocalizedStringKey("Passed") : (current ? LocalizedStringKey("Checking") : LocalizedStringKey("Waiting")))
    }

    private enum Step: Int, CaseIterable {
        case frame, align, focus, light

        private var titleKey: StaticString {
            switch self {
            case .frame: "capture.step.frame"
            case .align: "capture.step.align"
            case .focus: "capture.step.focus"
            case .light: "capture.step.light"
            }
        }

        private var defaultTitle: String.LocalizationValue {
            switch self {
            case .frame: "Frame"
            case .align: "Align"
            case .focus: "Focus"
            case .light: "Light"
            }
        }

        func title(locale: Locale) -> String {
            AppLocale.string(titleKey, defaultValue: defaultTitle, locale: locale)
        }

        var icon: String {
            switch self {
            case .frame: "viewfinder"
            case .align: "rectangle.dashed"
            case .focus: "scope"
            case .light: "sun.max"
            }
        }
    }
}
