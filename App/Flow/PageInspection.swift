import SwiftUI

struct PageInspection: View {
    let image: CGImage
    var subject: ScanSubject = .document
    var orientation: PageOrientation = .original
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var zoom: CGFloat = 1
    @GestureState private var magnification: CGFloat = 1

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                let size = orientation.displaySize(image)
                let width = size.width
                let height = size.height
                let fit = min(proxy.size.width / width, proxy.size.height / height)
                let scale = fit * clamped(zoom * magnification)
                ScrollView([.horizontal, .vertical]) {
                    Image(decorative: image, scale: 1, orientation: orientation.preview)
                        .resizable()
                        .frame(width: width * scale, height: height * scale)
                        .frame(minWidth: proxy.size.width, minHeight: proxy.size.height)
                        .accessibilityLabel(subject == .sign ? LocalizedStringKey("Sign photo") : "Page photo")
                }
                .background(Paper.wash)
                .simultaneousGesture(MagnifyGesture()
                    .updating($magnification) { value, state, _ in state = value.magnification }
                    .onEnded { zoom = clamped(zoom * $0.magnification) })
            }
            .navigationTitle(subject == .sign ? LocalizedStringKey("Inspect photo") : "Inspect page")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Paper.canvas, for: .navigationBar, .bottomBar)
            .toolbarBackground(.visible, for: .navigationBar, .bottomBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Button("Zoom out", systemImage: "minus.magnifyingglass") {
                        zoom = clamped(zoom / 2)
                    }.disabled(zoom <= 1)
                    Spacer()
                    Text(Double(zoom).formatted(.percent.precision(.fractionLength(0))))
                        .monospacedDigit()
                        .accessibilityLabel(AppLocale.string("Zoom \(Double(zoom).formatted(.percent))", locale: locale))
                    Spacer()
                    Button("Zoom in", systemImage: "plus.magnifyingglass") {
                        zoom = clamped(zoom * 2)
                    }.disabled(zoom >= 8)
                }
            }
        }
        .tint(Paper.accent)
    }

    private func clamped(_ scale: CGFloat) -> CGFloat { min(8, max(1, scale)) }
}
