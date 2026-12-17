import PageRectification
import SwiftUI

extension PageOrientation {
    var preview: Image.Orientation {
        switch self {
        case .automatic, .original: .up
        case .right: .right
        case .halfTurn: .down
        case .left: .left
        }
    }

    func displaySize(_ image: CGImage) -> CGSize {
        let sideways = self == .left || self == .right
        return CGSize(width: sideways ? image.height : image.width, height: sideways ? image.width : image.height)
    }

    /// Keep stored handles in the source frame, with top-left first in each displayed view.
    func transform(_ corners: PageCorners?, inverse: Bool = false) -> PageCorners? {
        guard let corners, self != .automatic, self != .original else { return corners }
        let count = inverse ? 4 - Int(rawValue) : Int(rawValue)
        var points = corners.points
        for _ in 0..<count {
            points = [3, 0, 1, 2].map { CGPoint(x: 1 - points[$0].y, y: points[$0].x) }
        }
        return PageCorners(points)
    }
}

/// Corners are normalized to the upright photo, with its origin at the top left.
struct PageOutline: Shape {
    let corners: PageCorners

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addLines(corners.points.map {
            CGPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height)
        })
        path.closeSubpath()
        return path
    }
}

struct PageCornerEditor: View {
    let image: CGImage
    let orientation: PageOrientation
    let detected: PageCorners?
    let onSave: (PageCorners?) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var draft: PageCorners?
    @State private var drag: (index: Int, origin: CGPoint)?

    private var corners: PageCorners { draft ?? .fullImage }
    private static let cornerLabelKeys: [String.LocalizationValue] = [
        "Top left corner", "Top right corner", "Bottom right corner", "Bottom left corner"
    ]

    init(image: CGImage, orientation: PageOrientation = .original, selection: PageCorners?, detected: PageCorners?, onSave: @escaping (PageCorners?) -> Void) {
        self.image = image
        self.orientation = orientation
        let displayedSelection = orientation.transform(selection)
        let displayedDetection = orientation.transform(detected)
        self.detected = displayedDetection
        self.onSave = { draft in
            if draft == displayedSelection { onSave(selection) }
            else if draft == displayedDetection { onSave(detected) }
            else { onSave(orientation.transform(draft, inverse: true)) }
        }
        _draft = State(initialValue: displayedSelection)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                GeometryReader { proxy in
                    let source = orientation.displaySize(image)
                    let scale = min(proxy.size.width / source.width, proxy.size.height / source.height)
                    let size = CGSize(width: source.width * scale, height: source.height * scale)
                    if size.width > 0, size.height > 0 {
                        canvas(size: size)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .padding(24) // Leave room for the touch targets even at the image edges.
                .background(Paper.wash)
                VStack(spacing: 4) {
                    Text("Drag each corner to the edge of the sheet.")
                        .font(.subheadline)
                        .foregroundStyle(Paper.ink)
                        .multilineTextAlignment(.center)
                    Button("Reset corners", systemImage: "arrow.counterclockwise") { draft = detected }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                        .disabled(draft == detected)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
            }
            .background(Paper.canvas)
            .navigationTitle("Adjust corners")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onSave(draft)
                        dismiss()
                    }
                }
            }
        }
        .tint(Paper.accent)
    }

    private func canvas(size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            Image(decorative: image, scale: 1, orientation: orientation.preview)
                .resizable()
            Canvas { context, bounds in
                let rect = CGRect(origin: .zero, size: bounds)
                let outline = PageOutline(corners: corners).path(in: rect)
                var mask = Path(rect)
                mask.addPath(outline)
                context.fill(mask, with: .color(.black.opacity(0.43)), style: FillStyle(eoFill: true))
                context.stroke(outline, with: .color(.white), lineWidth: 4)
                context.stroke(outline, with: .color(Paper.accentOnLight), lineWidth: 2)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            ForEach(0..<4, id: \.self) { index in
                handle(index, size: size)
            }
            if let drag {
                loupe(at: corners.points[drag.index], size: size)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private func handle(_ index: Int, size: CGSize) -> some View {
        let point = corners.points[index]
        return Circle()
            .fill(Paper.accentOnLight)
            .strokeBorder(.white, lineWidth: 2.5)
            .frame(width: 20, height: 20)
            .shadow(color: .black.opacity(0.4), radius: 2)
            .frame(width: 46, height: 46)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .onChanged { value in
                    if drag == nil { drag = (index, point) }
                    guard let drag, drag.index == index else { return }
                    let origin = drag.origin
                    move(index, to: CGPoint(x: origin.x + value.translation.width / size.width,
                                            y: origin.y + value.translation.height / size.height))
                }
                .onEnded { _ in
                    if drag?.index == index { drag = nil }
                })
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(AppLocale.string(Self.cornerLabelKeys[index], locale: locale))
            .accessibilityValue(AppLocale.string("\(Int((point.x * 100).rounded()))% across, \(Int((point.y * 100).rounded()))% down", locale: locale))
            .accessibilityAction(named: LocalizedStringKey("Move left")) { move(index, to: CGPoint(x: point.x - 0.01, y: point.y)) }
            .accessibilityAction(named: LocalizedStringKey("Move right")) { move(index, to: CGPoint(x: point.x + 0.01, y: point.y)) }
            .accessibilityAction(named: LocalizedStringKey("Move up")) { move(index, to: CGPoint(x: point.x, y: point.y - 0.01)) }
            .accessibilityAction(named: LocalizedStringKey("Move down")) { move(index, to: CGPoint(x: point.x, y: point.y + 0.01)) }
            .accessibilityIdentifier("pageCorner\(index)")
            .position(x: point.x * size.width, y: point.y * size.height)
    }

    private func move(_ index: Int, to point: CGPoint) {
        var points = corners.points
        points[index] = CGPoint(x: min(1, max(0, point.x)), y: min(1, max(0, point.y)))
        let size = orientation.displaySize(image)
        if points[index] != corners.points[index], let moved = PageCorners(points, imageSize: size) { draft = moved }
    }

    private func loupe(at point: CGPoint, size: CGSize) -> some View {
        let diameter = min(90, size.width * 0.42, size.height * 0.42)
        return Canvas { context, bounds in
            let center = CGPoint(x: bounds.width / 2, y: bounds.height / 2)
            let zoomed = CGSize(width: size.width * 2.5, height: size.height * 2.5)
            context.fill(Path(CGRect(origin: .zero, size: bounds)), with: .color(Paper.wash))
            context.draw(Image(decorative: image, scale: 1, orientation: orientation.preview), in: CGRect(
                x: center.x - point.x * zoomed.width, y: center.y - point.y * zoomed.height,
                width: zoomed.width, height: zoomed.height))
            let target = Path(ellipseIn: CGRect(x: center.x - 3, y: center.y - 3, width: 6, height: 6))
            context.stroke(target, with: .color(.white), lineWidth: 3)
            context.stroke(target, with: .color(Paper.accentOnLight), lineWidth: 1.5)
        }
        .frame(width: diameter, height: diameter)
        .clipShape(Circle())
        .overlay { Circle().strokeBorder(.white, lineWidth: 2) }
        .shadow(radius: 2)
        .position(x: point.x < 0.5 ? size.width - diameter / 2 : diameter / 2, y: diameter / 2)
    }
}
