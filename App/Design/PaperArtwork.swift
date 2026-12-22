import SwiftUI

/// The website's guide uses a 344 × 212 drawing area. Keep all details, including
/// the outlined letters, in that coordinate space. Instructions live in the views.
struct PaperArtwork: View {
    enum Subject { case cover, lighting, framing, sign, translation }
    let subject: Subject

    @Environment(\.colorScheme) private var colorScheme
    private var dark: Bool { colorScheme == .dark }
    private let ink = Paper.color(0x314E6A)

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 344, y: size.height / 212)
            switch subject {
            case .cover: cover(in: context)
            case .lighting: lighting(in: context)
            case .framing: framing(in: context)
            case .sign: sign(in: context)
            case .translation: translation(in: context)
            }
            context.fill(Self.grain, with: .color(ink.opacity(0.13)))
        }
        .aspectRatio(344.0 / 212, contentMode: .fit)
        .background(background)
        .clipShape(.rect(cornerRadius: Paper.panelRadius))
        .accessibilityHidden(true)
    }

    private var background: LinearGradient {
        let board = subject == .cover || subject == .sign
        let colors: [UInt32]
        if board {
            colors = dark ? [0x324A63, 0x182A3E] : [0x3F5872, 0x23384F]
        } else {
            colors = dark ? [0x526B80, 0x2B3F56] : [0xE8EEF1, 0xCED9E4]
        }
        return LinearGradient(colors: colors.map(Paper.color), startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private func cover(in context: GraphicsContext) {
        var back = context
        back.translateBy(x: 186, y: 112)
        back.rotate(by: .degrees(13))
        sheet(in: back, rect: CGRect(x: -65, y: -76, width: 130, height: 152), color: Paper.color(0xA2B3C7))
        page(in: context, x: 162, y: 103, scaleX: 0.97, scaleY: 1.13, angle: -10)
    }

    private func lighting(in context: GraphicsContext) {
        let light = Paper.color(0xFFF8CE)
        let beam = line([(137, 14), (207, 14), (302, 212), (42, 212)])
        context.fill(beam, with: .linearGradient(Gradient(colors: [light.opacity(dark ? 0.3 : 1), light.opacity(0.06)]),
                                                 startPoint: CGPoint(x: 172, y: 14), endPoint: CGPoint(x: 172, y: 212)))
        var back = context
        back.translateBy(x: 167, y: 121)
        back.rotate(by: .degrees(-8))
        sheet(in: back, rect: CGRect(x: -75, y: -65, width: 150, height: 130), color: Paper.color(0xA2B3C7))
        page(in: context, x: 172, y: 114.8, scaleX: 1, scaleY: 0.9)

        let sun = Path(ellipseIn: CGRect(x: 164, y: 15, width: 16, height: 16))
        let outline = dark ? Paper.color(0xFFF6D8) : ink
        context.fill(sun, with: .color(Paper.color(0xF6D88F)))
        stroke(sun, in: context, color: outline)
        for index in 0..<8 {
            var ray = context
            ray.translateBy(x: 172, y: 23)
            ray.rotate(by: .degrees(Double(index) * 45))
            stroke(line([(0, -17), (0, -13)]), in: ray, color: outline)
        }
        stroke(line([(140, 55), (140, 43), (152, 43)]), in: context, color: outline)
        stroke(line([(192, 43), (204, 43), (204, 55)]), in: context, color: outline)
    }

    private func framing(in context: GraphicsContext) {
        var back = context
        back.translateBy(x: 163, y: 113)
        back.rotate(by: .degrees(-7))
        sheet(in: back, rect: CGRect(x: -96, y: -83, width: 192, height: 166),
              radius: 24, color: Paper.color(dark ? 0x172636 : 0x23384F))
        let phone = CGRect(x: 76, y: 22, width: 192, height: 166)
        let viewfinder = Path(roundedRect: phone, cornerRadius: 24)
        context.fill(viewfinder, with: .color(Paper.color(0x3C5876)))
        if dark {
            stroke(viewfinder, in: context, color: Paper.color(0xADB8C7).opacity(0.65), width: 1)
        }
        page(in: context, x: 171.96, y: 103.88, scaleX: 0.68, scaleY: 0.79)
        for x in [CGFloat(108), 236] {
            for y in [CGFloat(36), 171] {
                let corner = line([(x, y + (y == 36 ? 18 : -18)), (x, y), (x + (x == 108 ? 18 : -18), y)])
                stroke(corner, in: context, color: Paper.color(0xFFFAE8))
            }
        }
        stroke(line([(160, 180), (184, 180)]), in: context, color: Paper.color(0xADB8C7))
    }

    private func sign(in context: GraphicsContext) {
        let hardware = Paper.color(0xA1B2C5)
        let plate = CGRect(x: 44, y: 45, width: 256, height: 122)
        sheet(in: context, rect: plate.offsetBy(dx: 2, dy: 5), radius: 10, color: hardware)
        sheet(in: context, rect: plate, radius: 10, shadow: false)
        for x in [CGFloat(60), 284] {
            context.fill(Path(ellipseIn: CGRect(x: x - 3.3, y: 56.7, width: 6.6, height: 6.6)), with: .color(hardware))
        }
        let frame = Path(CGRect(x: 83, y: 80, width: 39, height: 52))
        context.fill(frame, with: .color(Paper.color(0xB1C4CE)))
        stroke(frame, in: context, color: ink, width: 4)
        let door = line([(83, 80), (108, 73), (108, 139), (83, 132), (83, 80)])
        context.fill(door, with: .color(ink))
        stroke(door, in: context, color: ink)
        let knob = CGRect(x: 98.4, y: 103.4, width: 5.2, height: 5.2)
        context.fill(Path(ellipseIn: knob), with: .color(Paper.color(0xFFF6E3)))
        context.fill(dots("⠑⠭⠊⠞", x: 161, y: 96, step: 10, advance: 28, radius: 3.25), with: .color(ink))
    }

    private func translation(in context: GraphicsContext) {
        page(in: context, x: 105, y: 106, scaleX: 0.76, scaleY: 0.93, angle: -10)
        var printPage = context
        printPage.translateBy(x: 239, y: 106)
        printPage.rotate(by: .degrees(10))
        sheet(in: printPage, rect: CGRect(x: -55, y: -67, width: 110, height: 134))

        var letters = line([(-36, -18), (-25, -46), (-14, -18)])
        letters.addPath(line([(-32, -28), (-18, -28)]))
        letters.addPath(line([(-40, -18), (-31, -18)]))
        letters.addPath(line([(-19, -18), (-10, -18)]))
        letters.move(to: CGPoint(x: -3, y: -32))
        letters.addCurve(to: CGPoint(x: 9, y: -32), control1: CGPoint(x: -3, y: -38), control2: CGPoint(x: 9, y: -39))
        letters.addLine(to: CGPoint(x: 9, y: -19))
        letters.addQuadCurve(to: CGPoint(x: 13, y: -19), control: CGPoint(x: 9, y: -16))
        letters.move(to: CGPoint(x: 9, y: -30))
        letters.addCurve(to: CGPoint(x: 9, y: -23), control1: CGPoint(x: -18, y: -26), control2: CGPoint(x: -2, y: -10))
        stroke(letters, in: printPage, color: ink, width: 2.6)
        for (index, width) in [CGFloat(69), 54, 65, 38].enumerated() {
            let y = CGFloat(index * 13 - 3)
            stroke(line([(-37, y), (width - 37, y)]), in: printPage, color: ink.opacity(0.76), width: 2)
        }

        let button = Path(ellipseIn: CGRect(x: 151, y: 85, width: 42, height: 42))
        context.fill(button, with: .color(Paper.color(0x2B4057)))
        var arrow = line([(162, 106), (182, 106)])
        arrow.addPath(line([(174, 98), (182, 106), (174, 114)]))
        stroke(arrow, in: context, color: Paper.color(0xFFF8E8), width: 3.2)
    }

    private func sheet(in context: GraphicsContext, rect: CGRect, radius: CGFloat = 3,
                       color: Color? = nil, shadow: Bool = true) {
        var layer = context
        if shadow {
            let shade = Paper.color(0x172F49).opacity(dark ? 0.48 : 0.24)
            layer.addFilter(.shadow(color: shade, radius: 4, x: 2, y: 5))
        }
        let path = Path(roundedRect: rect, cornerRadius: radius)
        if let color {
            layer.fill(path, with: .color(color))
        } else {
            let paper = [Paper.color(dark ? 0xF5E7CF : 0xFFF7E5), Paper.color(dark ? 0xD9C9AC : 0xF3E5C9)]
            let end = CGPoint(x: rect.minX + rect.width * 0.45, y: rect.maxY)
            layer.fill(path, with: .linearGradient(Gradient(colors: paper), startPoint: rect.origin, endPoint: end))
        }
    }

    private func page(in context: GraphicsContext, x: CGFloat, y: CGFloat,
                      scaleX: CGFloat, scaleY: CGFloat, angle: Double = 0) {
        var page = context
        page.translateBy(x: x, y: y)
        page.rotate(by: .degrees(angle))
        page.scaleBy(x: scaleX, y: scaleY)
        page.translateBy(x: -72, y: -72)
        sheet(in: page, rect: CGRect(x: 0, y: 0, width: 144, height: 144))
        let lines = ["⠃⠗⠁⠊⠇⠇⠑", "⠁⠀⠏⠁⠛⠑", "⠞⠕⠀⠗⠑⠁⠙", "⠞⠕⠙⠁⠽"]
        for (index, line) in lines.enumerated() {
            let cells = dots(line, x: 24, y: CGFloat(28 + index * 25), step: 5, advance: 15, radius: 1.6)
            page.fill(cells, with: .color(Paper.color(0x334E68)))
        }
    }

    private func dots(_ text: String, x: CGFloat, y: CGFloat, step: CGFloat, advance: CGFloat, radius: CGFloat) -> Path {
        var path = Path()
        for (index, cell) in text.unicodeScalars.enumerated() {
            let mask = cell.value - 0x2800
            for bit in 0..<6 where mask & (1 << bit) != 0 {
                let cx = x + CGFloat(index) * advance + CGFloat(bit / 3) * step
                let cy = y + CGFloat(bit % 3) * step
                path.addEllipse(in: CGRect(x: cx - radius, y: cy - radius, width: radius * 2, height: radius * 2))
            }
        }
        return path
    }

    private func line(_ points: [(CGFloat, CGFloat)]) -> Path {
        var path = Path()
        path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
        return path
    }

    private func stroke(_ path: Path, in context: GraphicsContext, color: Color, width: CGFloat = 3) {
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    private static let grain: Path = {
        var path = Path()
        for index in 0..<850 {
            let x = CGFloat((index * 769) % 1031) / 1031 * 344
            let y = CGFloat((index * index * 13 + index * 312) % 1193) / 1193 * 212
            path.addEllipse(in: CGRect(x: x, y: y, width: 0.9, height: 0.55))
        }
        return path
    }()
}
