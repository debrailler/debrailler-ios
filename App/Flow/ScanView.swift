import PhotosUI
import SwiftUI

struct ScanView: View {
    static let guideCompletionKey = "hasSeenScanGuide"

    @EnvironmentObject private var settings: AppSettings
    @Environment(\.locale) private var locale
    @StateObject private var session: ScanSession
    @AppStorage(ScanView.guideCompletionKey) private var guideComplete = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var photosOpen = false
    @State private var cameraOpen = false
    @State private var photoAfterCamera = false
    @State private var replayingGuide = false
    @State private var enlarged = false
    @State private var adjustingCorners = false
    @State private var showingScan = false
    @State private var showingSettings = false
    @State private var syncedDefaultSide = false
    @AccessibilityFocusState(for: .voiceOver) private var recognitionFailureFocused: Bool
    @AppStorage("lastScanSubject") private var lastSubject = ScanSubject.document

    #if DEBUG && targetEnvironment(simulator)
    private let developmentReader: Bool

    init(developmentReader: Bool = DevelopmentScan.enabled) {
        self.developmentReader = developmentReader
        if developmentReader {
            _session = StateObject(wrappedValue: ScanSession(recognizer: DevelopmentScan(), signRecognizer: DevelopmentScan()))
        } else {
            _session = StateObject(wrappedValue: ScanSession())
        }
    }
    #else
    init() { _session = StateObject(wrappedValue: ScanSession()) }
    #endif

    private var showFirstRun: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-skip-onboarding") { return false }
        #endif
        #if DEBRAILLER_INSTRUMENTS
        if ProcessInfo.processInfo.arguments.contains("--profile-staged-page")
            || ProcessInfo.processInfo.arguments.contains(NaturalSceneProfile.argument) { return false }
        #endif
        return !guideComplete
    }

    var body: some View {
        Group {
            if showFirstRun {
                ScanGuide(replay: false) {
                    withAnimation(.easeOut(duration: 0.20)) { guideComplete = true }
                }
            } else {
                scanner
            }
        }
        .background(Paper.canvas.ignoresSafeArea())
        .tint(Paper.accent)
    }

    private var scanner: some View {
        NavigationStack {
            home
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(isPresented: $showingScan) {
                    scan
                        .navigationTitle(navigationTitle)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar(.visible, for: .navigationBar)
                        .toolbarBackground(Paper.canvas, for: .navigationBar)
                        .toolbarBackground(.visible, for: .navigationBar)
                }
                .navigationDestination(isPresented: $showingSettings) {
                    SettingsView()
                }
        }
        .onAppear {
            if !syncedDefaultSide {
                syncedDefaultSide = true
                session.selectSubject(lastSubject)
                session.applyDefaultSide(settings.defaultPageSide)
            }
        }
        .onChange(of: settings.defaultPageSide) { _, mode in
            session.applyDefaultSide(mode)
        }
        #if DEBRAILLER_INSTRUMENTS
        .task {
            if ProcessInfo.processInfo.arguments.contains(NaturalSceneProfile.argument) {
                await NaturalSceneProfile.shared.run()
                return
            }
            guard ProcessInfo.processInfo.arguments.contains("--profile-staged-page"),
                  case .input = session.stage else { return }
            do {
                let image = try await Task.detached {
                    let file = URL.documentsDirectory.appending(path: "phase5-smoke.jpg")
                    return try InputAdapter.orientedImage(from: Data(contentsOf: file))
                }.value
                session.review(image)
                session.recognize()
            } catch {
                session.importPhoto { throw error }
            }
        }
        #endif
        .onChange(of: scanActive) { _, active in showingScan = active }
        .onChange(of: showingScan) { _, visible in
            guard !visible else { return }
            session.cancel()
            session.retake()
        }
        .onChange(of: screenTitle) { _, title in
            guard showingScan else { return }
            // The focused error panel reads the failure and its detail together.
            if case .recognitionError = session.stage { return }
            UIAccessibility.post(notification: .announcement, argument: title)
        }
        .onChange(of: selectedPhoto) { _, item in
            guard let item else { return }
            selectedPhoto = nil
            session.importPhoto {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                try Task.checkCancellation()
                return try InputAdapter.orientedImage(from: data)
            }
        }
        .photosPicker(isPresented: $photosOpen, selection: $selectedPhoto, matching: .images,
                      preferredItemEncoding: .current)
        .fullScreenCover(isPresented: $cameraOpen, onDismiss: {
            if photoAfterCamera {
                photoAfterCamera = false
                photosOpen = true
            }
        }) {
            GuidedCaptureView(mode: session.side, subject: session.subject, onCapture: { image in
                session.review(image)
                cameraOpen = false
            }, onCancel: {
                cameraOpen = false
            }, onChoosePhoto: {
                photoAfterCamera = true
                cameraOpen = false
            })
            .environment(\.locale, settings.resolvedLocale)
            .preferredColorScheme(settings.theme.colorScheme)
        }
        .fullScreenCover(isPresented: $replayingGuide) {
            ScanGuide(replay: true) { replayingGuide = false }
                .environment(\.locale, settings.resolvedLocale)
                .preferredColorScheme(settings.theme.colorScheme)
        }
        .fullScreenCover(isPresented: $enlarged) {
            Group {
                if case let .review(image) = session.stage {
                    PageInspection(image: image, subject: session.subject, orientation: session.orientation)
                } else if case let .recognitionError(image, _) = session.stage {
                    PageInspection(image: image, subject: session.subject, orientation: session.orientation)
                }
            }
            .environment(\.locale, settings.resolvedLocale)
            .preferredColorScheme(settings.theme.colorScheme)
        }
        .fullScreenCover(isPresented: $adjustingCorners) {
            Group {
                switch session.stage {
                case .review(let image), .recognitionError(let image, _):
                    PageCornerEditor(image: image, orientation: session.orientation,
                                     selection: session.pageCorners, detected: session.detectedCorners) { corners in
                        guard corners != session.pageCorners else { return }
                        if let corners, corners != session.detectedCorners {
                            session.applyCorners(corners)
                        } else {
                            session.resetCorners()
                        }
                    }
                default: EmptyView()
                }
            }
            .environment(\.locale, settings.resolvedLocale)
            .preferredColorScheme(settings.theme.colorScheme)
        }
    }

    private var scanActive: Bool {
        if case .input = session.stage { return false }
        return true
    }

    private var home: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 8) {
                    HStack(spacing: 9) {
                        BrailleMark()
                        Text(verbatim: "Debrailler")
                            .font(.custom("Georgia", fixedSize: 22))
                            .tracking(-0.6)
                            .fixedSize()
                    }
                    Spacer(minLength: 8)
                    Button {
                        replayingGuide = true
                    } label: {
                        ViewThatFits(in: .horizontal) {
                            Label("Guide", systemImage: "book")
                                .fixedSize()
                                .padding(.horizontal, 12)
                            Image(systemName: "book")
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(minWidth: 44, minHeight: 44)
                        .background(Paper.sheet, in: Capsule())
                        .overlay { Capsule().strokeBorder(Paper.rule).allowsHitTesting(false) }
                    }
                    .buttonStyle(HeaderControlButtonStyle())
                    .foregroundStyle(Paper.accent)
                    .accessibilityLabel("Open scan guide")
                    .accessibilityIdentifier("guideButton")
                    Button {
                        showingSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.subheadline.weight(.semibold))
                            .frame(width: 44, height: 44)
                            .background(Paper.sheet, in: Circle())
                            .overlay { Circle().strokeBorder(Paper.rule).allowsHitTesting(false) }
                    }
                    .buttonStyle(HeaderControlButtonStyle())
                    .foregroundStyle(Paper.accent)
                    .accessibilityLabel("Settings")
                    .accessibilityIdentifier("settingsButton")
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Translate Braille")
                        .font(.largeTitle.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text(isSign ? LocalizedStringKey("Read the raised dots on a sign, label, or package.") : "Turn a photo of an embossed page into print text.")
                        .font(.body)
                        .foregroundStyle(Paper.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                VStack(spacing: 12) {
                    PaperArtwork(subject: isSign ? .sign : .cover)
                    subjectPicker
                }

                VStack(spacing: 10) {
                    Button {
                        cameraOpen = true
                    } label: {
                        Label("Scan with camera", systemImage: "camera")
                    }
                    .buttonStyle(PaperActionStyle())
                    photoButton
                }
                if !isSign { pageType }
                #if DEBUG && targetEnvironment(simulator)
                if developmentReader {
                    Button {
                        session.review(DevelopmentScan.page())
                    } label: {
                        Text(verbatim: "Open test page")
                    }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("openTestPage")
                }
                #endif
            }
            .frame(maxWidth: 460, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, 10)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity)
        }
        .background(Paper.canvas.ignoresSafeArea())
        .foregroundStyle(Paper.ink)
    }

    private var isSign: Bool { session.subject == .sign }

    private var subjectPicker: some View {
        ScanSubjectPicker(selection: Binding(get: { session.subject }, set: { choice in
            session.selectSubject(choice)
            lastSubject = choice
        }))
    }

    private var navigationTitle: String {
        switch session.stage {
        case .importing, .processing: ""
        default: screenTitle
        }
    }

    private var screenTitle: String {
        switch session.stage {
        case .input: AppLocale.string("Translate Braille", locale: locale)
        case .importing: AppLocale.string("Opening photo", locale: locale)
        case .review: AppLocale.string(isSign ? "Review sign" : "Review page", locale: locale)
        case .processing: AppLocale.string(isSign ? "Translating sign" : "Translating page", locale: locale)
        case .result: AppLocale.string("Result", locale: locale)
        case .importError: AppLocale.string("Photo unavailable", locale: locale)
        case .recognitionError: recognitionFailureTitle
        }
    }

    private var recognitionFailureTitle: String {
        AppLocale.string(isSign ? "Couldn’t read this sign" : "Couldn’t read this page", locale: locale)
    }

    private var scan: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Color.clear.frame(height: 0).id("pageTop").accessibilityHidden(true)
                    switch session.stage {
                    case .input:
                        EmptyView()
                    case .importing:
                        activity(title: "Opening photo", detail: "Preparing your image for review.") {
                            ProgressView().accessibilityLabel("Opening photo")
                        }
                        Button("Cancel", role: .cancel, action: session.cancel)
                            .buttonStyle(PaperActionStyle(primary: false))
                    case .review(let image):
                        review(image)
                    case .processing(_, let progress):
                        activity(title: isSign ? "Translating sign" : "Translating page",
                                 detail: isSign ? "Reading the raised dots in your photo." : "Reading the raised dots on your page.") {
                            ProgressView(value: progress)
                                .accessibilityLabel("Recognition progress")
                                .accessibilityValue(progress.formatted(.percent.precision(.fractionLength(0))))
                        }
                        Button("Cancel translation", role: .cancel, action: session.cancel)
                            .buttonStyle(PaperActionStyle(primary: false))
                    case .result(_, let output, _):
                        result(output)
                    case .importError(let detail):
                        notice(Text("Couldn’t open photo"), detail: detail)
                        photoButton
                        Button("Back to scanner", action: session.retake)
                            .buttonStyle(PaperActionStyle())
                    case .recognitionError(let image, let detail):
                        notice(Text(verbatim: recognitionFailureTitle), detail: detail)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(Text(verbatim: "\(recognitionFailureTitle). \(detail)"))
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("recognitionFailure")
                            .accessibilityFocused($recognitionFailureFocused)
                            .task { @MainActor in
                                guard UIAccessibility.isVoiceOverRunning else { return }
                                await Task.yield()
                                guard !Task.isCancelled else { return }
                                recognitionFailureFocused = true
                            }
                        review(image)
                    }
                }
                .frame(maxWidth: 540, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: screenTitle) { _, _ in proxy.scrollTo("pageTop", anchor: .top) }
        }
        .background(Paper.canvas.ignoresSafeArea())
        .foregroundStyle(Paper.ink)
    }

    private var photoButton: some View {
        Button {
            photosOpen = true
        } label: {
            Label("Import from Photos", systemImage: "photo.on.rectangle")
        }
        .buttonStyle(PaperActionStyle(primary: false))
    }

    private var pageType: some View {
        Menu {
            Picker("Page type", selection: $session.side) {
                ForEach(PageSideMode.allCases) { mode in
                    Text(mode.localizedLabel(locale: locale)).tag(mode)
                }
            }
        } label: {
            PaperMenuLabel(title: "Page type", systemImage: "doc.on.doc", value: session.side.localizedLabel(locale: locale))
        }
        .buttonStyle(.plain)
        .modifier(PaperPanel())
        .accessibilityLabel("Page type")
        .accessibilityValue(session.side.localizedLabel(locale: locale))
        .accessibilityIdentifier("pageTypePicker")
    }

    private var orientationPicker: some View {
        Menu {
            Picker("Page orientation", selection: $session.orientation) {
                ForEach(PageOrientation.allCases, id: \.self) { value in
                    Text(value.localizedLabel(locale: locale)).tag(value)
                }
            }
        } label: {
            PaperMenuLabel(title: "Page orientation", systemImage: "rotate.right",
                           value: session.orientation.localizedLabel(locale: locale))
        }
        .buttonStyle(.plain)
        .modifier(PaperPanel())
        .accessibilityLabel("Page orientation")
        .accessibilityValue(session.orientation.localizedLabel(locale: locale))
        .accessibilityIdentifier("pageOrientationPicker")
    }

    @ViewBuilder private func review(_ image: CGImage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Check your photo")
                .font(.title.bold())
                .accessibilityAddTraits(.isHeader)
            Text(isSign ? LocalizedStringKey("Make sure the dots are sharp and the entire label is visible.") : "Make sure the whole sheet is visible and the raised dots look sharp.")
                .foregroundStyle(Paper.muted)
                .fixedSize(horizontal: false, vertical: true)
        }

        VStack(spacing: 0) {
            Button { enlarged = true } label: {
                Image(decorative: image, scale: 1, orientation: session.orientation.preview)
                    .resizable()
                    .scaledToFit()
                    .overlay {
                        if !isSign, let corners = session.orientation.transform(session.pageCorners) {
                            let outline = PageOutline(corners: corners)
                            outline.stroke(.white, lineWidth: 3)
                            outline.stroke(Paper.accentOnLight, lineWidth: 1.5)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: 290)
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(Paper.wash)
            }
            .accessibilityHidden(true)
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
            layout {
                Button { enlarged = true } label: {
                    Label("Inspect photo", systemImage: "plus.magnifyingglass")
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(isSign ? LocalizedStringKey("Inspect full-size photo") : "Inspect full-size page")
                if !isSign {
                    Button { adjustingCorners = true } label: {
                        Label("Adjust corners", systemImage: "crop")
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .contentShape(Rectangle())
                    }
                    .disabled(session.isDetectingCorners)
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Paper.accent)
            .padding(.horizontal, 4)
        }
        .buttonStyle(.plain)
        .clipShape(.rect(cornerRadius: Paper.radius))
        .modifier(PaperPanel())

        if !isSign {
            VStack(spacing: 10) {
                pageType
                orientationPicker
            }
        }
        VStack(spacing: 10) {
            Button(action: session.recognize) {
                Label(isSign ? LocalizedStringKey("Translate sign") : "Translate page", systemImage: "text.viewfinder")
            }
            .buttonStyle(PaperActionStyle())
            Button(isSign ? LocalizedStringKey("Retake or import another photo") : "Retake or import another page", action: session.retake)
                .buttonStyle(PaperActionStyle(primary: false))
        }
    }

    @ViewBuilder private func result(_ output: BrailleResult) -> some View {
        if !isSign && session.orientation == .automatic && output.quarterTurns == 2 {
            Label("Page rotated 180° automatically", systemImage: "rotate.right")
                .font(.subheadline)
                .foregroundStyle(Paper.muted)
        }
        if output.text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "⠀"))).isEmpty {
            notice(Text("No Braille detected"),
                   detail: AppLocale.string(isSign ? "Move closer and face the sign straight on, with your phone parallel to the dots." : "Try a sharper photo with the whole sheet in view and light coming from its top edge.", locale: locale))
        } else {
            PageTextView(transcript: output.text, defaultTable: settings.defaultBrailleTable)
                .id(output.id)
        }
        if !isSign {
            Button(action: session.reviewAgain) {
                Label("Review this photo again", systemImage: "arrow.uturn.backward")
            }
            .buttonStyle(PaperActionStyle(primary: false))
        }
        Button(action: session.retake) {
            Label(isSign ? LocalizedStringKey("Scan another sign") : "Scan another page", systemImage: "plus")
        }
        .buttonStyle(PaperActionStyle())
    }

    private func activity<Indicator: View>(title: LocalizedStringKey, detail: LocalizedStringKey,
                                           @ViewBuilder indicator: () -> Indicator) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title.bold()).accessibilityAddTraits(.isHeader)
            Text(detail).foregroundStyle(Paper.muted)
            indicator()
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .modifier(PaperPanel())
    }

    private func notice(_ title: Text, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label { title } icon: { Image(systemName: "exclamationmark.circle") }
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text(detail).foregroundStyle(Paper.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .modifier(PaperPanel())
    }
}

private struct HeaderControlButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.65 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
