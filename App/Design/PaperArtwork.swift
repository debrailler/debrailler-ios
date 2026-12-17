import SwiftUI

/// Fixed editorial artwork. The layout scales as a unit and instructional text lives in the view.
struct PaperArtwork: View {
    enum Subject { case cover, lighting, framing, sign, translation }
    let subject: Subject

    private let board = Paper.color(0x2B4057)
    private let field = Paper.color(0xDFE4EB)
    private let ivory = Paper.color(0xF5EBD6)
    private let backing = Paper.color(0xADB8C7)
    private let ink = Paper.accentOnLight

    var body: some View {
        GeometryReader { geometry in
            let scale = min(geometry.size.width / 344, geometry.size.height / 204)
            ZStack {
                (subject == .cover || subject == .sign ? board : field)
                ZStack {
                    switch subject {
                    case .cover: cover
                    case .lighting: lighting
                    case .framing: framing
                    case .sign: sign
                    case .translation: translation
                    }
                }
                .frame(width: 344, height: 204)
                .overlay { fibers }
                .scaleEffect(scale)
            }
            .clipped()
        }
        .aspectRatio(subject == .cover || subject == .sign ? 1.67 : 1.48, contentMode: .fit)
        .clipShape(.rect(cornerRadius: Paper.panelRadius))
        .accessibilityHidden(true)
    }

    private var cover: some View {
        ZStack {
            sheet(width: 129, height: 153, color: backing)
                .rotationEffect(.degrees(13))
                .offset(x: 14, y: 6)
            braillePage(width: 139, height: 163)
                .rotationEffect(.degrees(-10))
                .offset(x: -10, y: -3)
        }
    }

    private var lighting: some View {
        ZStack {
            Path { path in
                path.move(to: CGPoint(x: 123, y: 24))
                path.addLine(to: CGPoint(x: 221, y: 24))
                path.addLine(to: CGPoint(x: 273, y: 180))
                path.addLine(to: CGPoint(x: 71, y: 180))
                path.closeSubpath()
            }
            .fill(.linearGradient(colors: [ivory, ivory.opacity(0.12)], startPoint: .top, endPoint: .bottom))
            sheet(width: 149, height: 126, color: backing)
                .rotationEffect(.degrees(-7))
                .position(x: 169, y: 118)
            braillePage(width: 138, height: 125)
                .position(x: 173, y: 112)
            Image(systemName: "sun.max")
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(ink)
                .position(x: 172, y: 19)
            guide(width: 54, height: 21, color: ink.opacity(0.8))
                .rotationEffect(.degrees(180))
                .position(x: 172, y: 43)
        }
    }

    private var framing: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 23)
                .fill(board)
                .frame(width: 186, height: 160)
                .rotationEffect(.degrees(-6))
                .offset(x: -8, y: 10)
            RoundedRectangle(cornerRadius: 23)
                .fill(ink)
                .frame(width: 186, height: 160)
            braillePage(width: 92, height: 112)
            guide(width: 122, height: 132, color: ivory)
            Capsule()
                .fill(ivory.opacity(0.6))
                .frame(width: 25, height: 2)
                .offset(y: 73)
        }
    }

    private var sign: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9)
                .fill(backing)
                .frame(width: 247, height: 118)
                .offset(x: 2, y: 5)
            RoundedRectangle(cornerRadius: 9)
                .fill(ivory)
                .frame(width: 247, height: 118)
                .overlay {
                    Canvas { context, size in
                        let pinSize = CGSize(width: 5, height: 5)
                        for x in [CGFloat(12), size.width - 17] {
                            let pin = CGRect(origin: CGPoint(x: x, y: 12), size: pinSize)
                            context.fill(Path(ellipseIn: pin), with: .color(backing))
                        }
                        for (column, scalar) in "⠑⠭⠊⠞".unicodeScalars.enumerated() {
                            drawCell(scalar.value - 0x2800, at: CGPoint(x: 104 + column * 28, y: 54),
                                     step: 8, diameter: 5.5, filled: ink, in: context)
                        }
                    }
                }
                .overlay(alignment: .leading) {
                    Image(systemName: "door.left.hand.open")
                        .font(.system(size: 40, weight: .regular))
                        .foregroundStyle(ink)
                        .padding(.leading, 30)
                }
                .shadow(color: .black.opacity(0.20), radius: 3, y: 2)
        }
    }

    private var translation: some View {
        ZStack {
            braillePage(width: 106, height: 132)
                .rotationEffect(.degrees(-9))
                .position(x: 108, y: 105)
            sheet(width: 108, height: 132, color: ivory)
                .overlay(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: 9) {
                        Text(verbatim: "Aa")
                            .font(.custom("Georgia", size: 33, relativeTo: .title))
                        Capsule().frame(width: 63, height: 1)
                        Capsule().frame(width: 53, height: 1)
                        Capsule().frame(width: 61, height: 1)
                        Capsule().frame(width: 37, height: 1)
                    }
                    .foregroundStyle(ink)
                    .padding(13)
                }
                .rotationEffect(.degrees(9))
                .position(x: 236, y: 105)
            Image(systemName: "arrow.right")
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 36, height: 36)
                .foregroundStyle(ivory)
                .background(board, in: Circle())
                .position(x: 172, y: 106)
        }
    }

    private func sheet(width: CGFloat, height: CGFloat, color: Color) -> some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(color)
            .frame(width: width, height: height)
            .shadow(color: .black.opacity(0.22), radius: 5, x: 2, y: 4)
    }

    private func braillePage(width: CGFloat, height: CGFloat) -> some View {
        sheet(width: width, height: height, color: ivory)
            .overlay {
                Canvas { context, size in
                    let lines = ["⠃⠗⠁⠊⠇⠇⠑", "⠁⠀⠏⠁⠛⠑", "⠞⠕⠀⠗⠑⠁⠙", "⠞⠕⠙⠁⠽"]
                    let step = size.width / 36
                    let advance = step * 3.4
                    for (row, line) in lines.enumerated() {
                        for (column, scalar) in line.unicodeScalars.enumerated() {
                            let point = CGPoint(x: size.width * 0.18 + CGFloat(column) * advance,
                                                y: size.height * 0.20 + CGFloat(row) * size.height * 0.18)
                            drawCell(scalar.value - 0x2800, at: point, step: step, diameter: step * 0.68,
                                     filled: ink.opacity(0.83), in: context)
                        }
                    }
                }
            }
    }

    private func drawCell(_ mask: UInt32, at origin: CGPoint, step: CGFloat, diameter: CGFloat,
                          filled: Color, in context: GraphicsContext) {
        for column in 0..<2 {
            for row in 0..<3 {
                let dot = CGRect(x: origin.x + CGFloat(column) * step, y: origin.y + CGFloat(row) * step,
                                 width: diameter, height: diameter)
                if mask & (1 << (column * 3 + row)) != 0 {
                    context.fill(Path(ellipseIn: dot.offsetBy(dx: 0.5, dy: 0.8)), with: .color(.black.opacity(0.22)))
                    context.fill(Path(ellipseIn: dot), with: .color(filled))
                }
            }
        }
    }

    private func guide(width: CGFloat, height: CGFloat, color: Color) -> some View {
        Canvas { context, size in
            var outline = Path()
            let length = min(13, size.height * 0.36)
            for x in [0.0, size.width] {
                for y in [0.0, size.height] {
                    outline.move(to: CGPoint(x: x, y: y + (y == 0 ? length : -length)))
                    outline.addLine(to: CGPoint(x: x, y: y))
                    outline.addLine(to: CGPoint(x: x + (x == 0 ? length : -length), y: y))
                }
            }
            context.stroke(outline, with: .color(color), style: .init(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
        .frame(width: width, height: height)
    }

    private var fibers: some View {
        Canvas { context, size in
            var flecks = Path()
            for index in 0..<850 {
                let x = CGFloat((index * 769) % 1031) / 1031 * size.width
                let y = CGFloat((index * index * 13 + index * 312) % 1193) / 1193 * size.height
                flecks.addEllipse(in: CGRect(x: x, y: y, width: 0.9, height: 0.55))
            }
            context.fill(flecks, with: .color((subject == .cover || subject == .sign ? ivory : ink).opacity(0.19)))
        }
    }
}
