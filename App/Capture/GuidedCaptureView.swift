import SwiftUI

struct GuidedCaptureView: View {
    let mode: PageSideMode
    var subject: ScanSubject = .document
    let onCapture: (CGImage) -> Void
    let onCancel: () -> Void
    var onChoosePhoto: (() -> Void)? = nil

    @StateObject private var camera = GuidedCamera()
    @State private var previousIdleTimer: Bool?
    @State private var settledCue: CaptureCue?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background((usesViewfinder ? viewfinder : Paper.canvas).ignoresSafeArea())
                .navigationTitle(subject == .sign ? LocalizedStringKey("Capture a sign") : "Capture a page")
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(usesViewfinder ? viewfinder : Paper.canvas, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
                .toolbarColorScheme(usesViewfinder ? .dark : nil, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", action: onCancel)
                            .tint(usesViewfinder ? .white : Paper.accent)
                    }
                }
        }
        .onAppear { if scenePhase == .active { startCamera() } }
        .onDisappear {
            camera.stop()
            keepDisplayAwake(false)
        }
        .onChange(of: camera.status == .live && scenePhase == .active) { _, live in
            keepDisplayAwake(live)
            if !live { settledCue = nil }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { startCamera() } else { camera.stop() }
        }
        .onReceive(camera.$captured.compactMap { $0 }, perform: finishCapture)
    }

    @ViewBuilder private var content: some View {
        if let demo = Self.demo {
            livePreview(demo.display, demonstration: true) { finishCapture(demo.photo) }
        } else {
            switch camera.status {
            case .starting:
                loading("Opening camera…")
            case .denied:
                unavailable(
                    "Camera access is off",
                    detail: AppLocale.string(subject == .sign ? "Allow camera access in Settings to scan a sign or package." :
                                             "Allow camera access in Settings to scan an embossed page.", locale: locale),
                    icon: "camera",
                    action: ("Open Settings", openSettings)
                )
            case .interrupted:
                unavailable(
                    "Camera paused",
                    detail: AppLocale.string("Capture resumes when the rear camera is available.", locale: locale),
                    icon: "pause.circle"
                )
            case .failed(let message):
                unavailable(
                    "Camera unavailable",
                    detail: message,
                    icon: "camera",
                    action: ("Try again", startCamera)
                )
            case .live:
                if let frame = camera.display {
                    livePreview(frame, takePhoto: camera.captureStill)
                } else {
                    loading("Waiting for the camera…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .safeAreaInset(edge: .bottom, spacing: 0) {
                            controls(subject == .sign ? .signFocus : .frame, ready: false,
                                     takePhoto: camera.captureStill)
                        }
                }
            }
        }
    }

    private let viewfinder = Paper.color(0x151B23)

    private var usesViewfinder: Bool {
        Self.demo != nil || camera.status == .starting || camera.status == .live
    }

    private func startCamera() {
        guard Self.demo == nil else { return }
        settledCue = nil
        camera.start(mode: mode, subject: subject)
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }

    private func finishCapture(_ image: CGImage) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onCapture(image)
    }

    private func keepDisplayAwake(_ active: Bool) {
        if active, previousIdleTimer == nil {
            previousIdleTimer = UIApplication.shared.isIdleTimerDisabled
            UIApplication.shared.isIdleTimerDisabled = true
        } else if !active, let previousIdleTimer {
            UIApplication.shared.isIdleTimerDisabled = previousIdleTimer
            self.previousIdleTimer = nil
        }
    }

    private func loading(_ title: LocalizedStringKey) -> some View {
        ProgressView(title)
            .tint(.white)
            .foregroundStyle(.white)
    }

    private func unavailable(
        _ title: LocalizedStringKey,
        detail: String,
        icon: String,
        action: (title: LocalizedStringKey, perform: () -> Void)? = nil
    ) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(Paper.accent)
                    .frame(width: 58, height: 58)
                    .background(Paper.wash, in: Circle())
                    .accessibilityHidden(true)
                Text(title)
                    .font(.title.bold())
                    .foregroundStyle(Paper.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(detail)
                    .font(.body)
                    .foregroundStyle(Paper.muted)
                    .padding(.bottom, 8)
                if let onChoosePhoto {
                    Button(action: onChoosePhoto) {
                        Label("Import from Photos", systemImage: "photo.on.rectangle")
                    }
                    .buttonStyle(PaperActionStyle())
                    .accessibilityIdentifier("capturePhotoImport")
                }
                if let action {
                    Button(action.title, action: action.perform)
                        .buttonStyle(PaperActionStyle(primary: onChoosePhoto == nil))
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 440)
            .frame(maxWidth: .infinity)
            .padding(24)
            .padding(.top, 48)
        }
    }

    private func livePreview(
        _ frame: CameraDisplay,
        demonstration: Bool = false,
        takePhoto: @escaping () -> Void
    ) -> some View {
        let cue = CaptureCue(frame, subject: subject)
        let coaching = (cue == .ready ? cue : settledCue) ?? cue
        let ready = frame.checks.ready
        let preview = CaptureViewfinder(frame: frame, subject: subject, demonstration: demonstration)
        return GeometryReader { proxy in
            if typeSize.isAccessibilitySize {
                ScrollView {
                    preview.frame(height: min(proxy.size.height * 0.48, 330))
                    CaptureCoaching(cue: coaching)
                        .padding()
                        .background(Paper.sheet)
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    shutterBar(ready: ready, takePhoto: takePhoto)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 8)
                        .background(Paper.sheet)
                }
            } else {
                VStack(spacing: 0) {
                    preview
                    controls(coaching, ready: ready, takePhoto: takePhoto)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .task(id: cue) {
            // Keep the instruction steady when a check drops for a frame or two.
            if settledCue != nil, cue != .ready {
                do { try await Task.sleep(for: .milliseconds(320)) } catch { return }
            }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                settledCue = cue
            }
            guard UIAccessibility.isVoiceOverRunning else { return }
            do { try await Task.sleep(for: .milliseconds(650)) } catch { return }
            let announcement = "\(cue.title(locale: locale)). \(cue.detail(locale: locale))"
            UIAccessibility.post(notification: .announcement, argument: announcement)
        }
    }

    private func controls(_ cue: CaptureCue, ready: Bool, takePhoto: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            CaptureCoaching(cue: cue)
                .equatable()
            Divider().overlay(Paper.rule)
            shutterBar(ready: ready, takePhoto: takePhoto)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: Paper.panelRadius, topTrailingRadius: Paper.panelRadius)
                .fill(Paper.sheet)
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private func shutterBar(ready: Bool, takePhoto: @escaping () -> Void) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                photoAction
                    .frame(maxWidth: .infinity, alignment: .leading)
                shutter(takePhoto: takePhoto)
                autoStatus(ready)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            VStack(spacing: 8) {
                autoStatus(ready)
                shutter(takePhoto: takePhoto)
                photoAction
            }
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private var photoAction: some View {
        if let onChoosePhoto {
            Button(action: onChoosePhoto) {
                Label("Photos", systemImage: "photo.on.rectangle")
                    .font(.subheadline.weight(.semibold))
                    .fixedSize()
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Paper.accent)
            .accessibilityLabel("Import from Photos")
            .accessibilityIdentifier("capturePhotoImport")
        } else {
            Color.clear.accessibilityHidden(true)
        }
    }

    private func shutter(takePhoto: @escaping () -> Void) -> some View {
        Button(action: takePhoto) {
            Circle()
                .strokeBorder(Paper.accent, lineWidth: 2)
                .padding(4)
                .background(Paper.accent.opacity(0.15), in: Circle())
                .overlay {
                    Circle()
                        .fill(Paper.accent)
                        .padding(10)
                }
                .frame(width: 58, height: 58)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Take photo")
        .accessibilityHint("Takes a still photo now.")
    }

    @ViewBuilder private func autoStatus(_ ready: Bool) -> some View {
        if subject == .document {
            Label("Auto capture", systemImage: ready ? "checkmark.circle.fill" : "circle.dotted")
                .font(.caption.weight(.semibold))
                .foregroundStyle(ready ? Paper.accent : Paper.muted)
                .fixedSize()
                .accessibilityValue(ready ? LocalizedStringKey("Ready") : LocalizedStringKey("Waiting for all checks"))
        } else {
            Color.clear.frame(height: 0).accessibilityHidden(true)
        }
    }
}

private struct CaptureViewfinder: View {
    let frame: CameraDisplay
    let subject: ScanSubject
    let demonstration: Bool

    var body: some View {
        GeometryReader { proxy in
            let ratio = CGFloat(frame.preview.width) / CGFloat(frame.preview.height)
            let width = min(proxy.size.width, proxy.size.height * ratio)
            let height = width / ratio
            Image(decorative: frame.preview, scale: 1)
                .resizable()
                .frame(width: width, height: height)
                .overlay {
                    if subject == .sign {
                        HStack {
                            Capsule().frame(width: 2, height: height / 7)
                            Spacer()
                            Capsule().frame(width: 2, height: height / 7)
                        }
                        .frame(width: width * 0.72)
                        .foregroundStyle(.white.opacity(0.82))
                        .shadow(color: .black, radius: 1)
                    } else {
                        CaptureFrameOverlay(quad: frame.quad, ready: frame.checks.ready)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .overlay(alignment: .topLeading) {
            if demonstration {
                Text("Simulator preview")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.72), in: Capsule())
                    .padding(16)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct CaptureFrameOverlay: View {
    let quad: CaptureQuad?
    let ready: Bool

    var body: some View {
        Canvas { context, size in
            let guide = CGRect(origin: .zero, size: size)
                .insetBy(dx: size.width * 0.03, dy: size.height * 0.03)
            let length = min(20, guide.width * 0.18)
            let corners: [(CGPoint, CGFloat, CGFloat)] = [
                (CGPoint(x: guide.minX, y: guide.minY), 1, 1),
                (CGPoint(x: guide.maxX, y: guide.minY), -1, 1),
                (CGPoint(x: guide.maxX, y: guide.maxY), -1, -1),
                (CGPoint(x: guide.minX, y: guide.maxY), 1, -1)
            ]
            let brackets = Path { path in
                for (corner, x, y) in corners {
                    path.move(to: CGPoint(x: corner.x + length * x, y: corner.y))
                    path.addLine(to: corner)
                    path.addLine(to: CGPoint(x: corner.x, y: corner.y + length * y))
                }
            }
            context.stroke(brackets, with: .color(.black.opacity(0.65)),
                           style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            context.stroke(brackets, with: .color(.white),
                           style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))

            guard let quad else { return }
            let outline = Path { path in
                path.addLines(quad.corners.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) })
                path.closeSubpath()
            }
            context.stroke(outline, with: .color(.black.opacity(0.65)), lineWidth: 4)
            context.stroke(outline, with: .color(ready ? Paper.accentOnDark : .white.opacity(0.86)), lineWidth: 1.5)
        }
    }
}

private struct CaptureDemo {
    let photo: CGImage
    let display: CameraDisplay

    #if DEBUG && targetEnvironment(simulator)
    init() {
        let staged = URL.documentsDirectory.appending(path: "phase5-smoke.jpg")
        let source = (try? InputAdapter.orientedImage(from: Data(contentsOf: staged))) ?? DevelopmentScan.page()
        let width = 540
        let height = 760
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        let sourceRatio = CGFloat(source.width) / CGFloat(source.height)
        let pageWidth = min(430, 580 * sourceRatio)
        let pageHeight = pageWidth / sourceRatio
        let page = CGRect(x: (CGFloat(width) - pageWidth) / 2, y: (CGFloat(height) - pageHeight) / 2,
                          width: pageWidth, height: pageHeight)
        if let context {
            context.setFillColor(red: 0.19, green: 0.21, blue: 0.19, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.setShadow(offset: CGSize(width: 1, height: -6), blur: 16, color: CGColor(gray: 0, alpha: 0.5))
            context.draw(source, in: page)
        }
        let quad = CaptureQuad([
            CGPoint(x: page.minX / CGFloat(width), y: 1 - page.maxY / CGFloat(height)),
            CGPoint(x: page.maxX / CGFloat(width), y: 1 - page.maxY / CGFloat(height)),
            CGPoint(x: page.maxX / CGFloat(width), y: 1 - page.minY / CGFloat(height)),
            CGPoint(x: page.minX / CGFloat(width), y: 1 - page.minY / CGFloat(height))
        ])
        let ready = ProcessInfo.processInfo.arguments.contains("--ui-test-capture-ready")
        photo = source
        display = CameraDisplay(
            preview: context?.makeImage() ?? source,
            quad: quad,
            checks: CaptureChecks(framed: true, aligned: true, sharp: true, lighting: ready ? .top : .unclear)
        )
    }
    #endif
}

private extension GuidedCaptureView {
    static let demo: CaptureDemo? = {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--ui-test-capture") {
            return CaptureDemo()
        }
        #endif
        return nil
    }()
}
