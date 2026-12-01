import SwiftUI

enum GarmentRenderer {
    static func draw(_ template: GarmentTemplate, style: GarmentStyle, seed: UInt64, in context: inout GraphicsContext, size: CGSize) {
        let box = GarmentTemplate.viewBox
        let scale = min(size.width / box.width, size.height / box.height)
        context.translateBy(x: (size.width - box.width * scale) / 2, y: (size.height - box.height * scale) / 2)
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: box.midX, y: 0)
        context.scaleBy(x: style.fitScale, y: 1)
        context.translateBy(x: -box.midX, y: 0)

        let palette = Palette(style)
        let options = Options(template.attributes)
        for shape in template.shapes(for: style.traits) {
            let path = shape.path
            switch shape.role {
            case "body", "trim", "rib":
                let fill = shape.role == "body" ? palette.base : palette.base.darker(shape.role == "rib" ? 0.05 : 0.03)
                context.fill(path, with: .color(fill.color))
                context.drawLayer { layer in
                    layer.clip(to: path)
                    if shape.role == "rib" {
                        drawLines(in: &layer, vertical: true, spacing: 2.6, width: 0.7, color: palette.seam.color.opacity(palette.isDark ? 0.18 : 0.2))
                    } else {
                        drawPattern(style, palette: palette, options: options, seed: seed, in: &layer)
                        drawTexture(style.texture == .none ? options.texture : style.texture, palette: palette, seed: seed, in: &layer)
                    }
                    layer.fill(Path(box), with: .linearGradient(
                        Gradient(stops: [
                            .init(color: .white.opacity(palette.isDark ? 0.07 : 0.12), location: 0),
                            .init(color: .clear, location: 0.42),
                            .init(color: .black.opacity(palette.isDark ? 0.2 : 0.12), location: 1),
                        ]),
                        startPoint: CGPoint(x: 50, y: 20),
                        endPoint: CGPoint(x: 190, y: 300)
                    ))
                }
                context.stroke(path, with: .color(palette.outline.color), style: StrokeStyle(lineWidth: 1.1, lineJoin: .round))
            case "accent":
                let accent = style.accents.first ?? (palette.isLight ? palette.base.darker(0.45) : palette.base.lighter(0.6))
                context.fill(path, with: .color(accent.color))
                context.drawLayer { layer in
                    layer.clip(to: path)
                    drawLines(in: &layer, vertical: true, spacing: 2.6, width: 0.7, color: palette.outline.color.opacity(0.12))
                }
                context.stroke(path, with: .color(palette.outline.color), style: StrokeStyle(lineWidth: 1.1, lineJoin: .round))
            case "inner":
                context.fill(path, with: .color(palette.inner.color))
                context.stroke(path, with: .color(palette.outline.color), style: StrokeStyle(lineWidth: 1.1, lineJoin: .round))
            case "midsole":
                context.fill(path, with: .color(palette.base.mixed(with: RGB(r: 0.97, g: 0.96, b: 0.93), 0.85).color))
                context.stroke(path, with: .color(palette.outline.color), style: StrokeStyle(lineWidth: 1.1, lineJoin: .round))
            case "sole":
                context.fill(path, with: .color(palette.base.mixed(with: RGB(r: 0.12, g: 0.1, b: 0.09), 0.75).color))
                context.stroke(path, with: .color(palette.outline.color), style: StrokeStyle(lineWidth: 1.1, lineJoin: .round))
            case "lace":
                let lace = palette.isDark ? palette.base.lighter(0.3) : palette.base.darker(0.22)
                context.stroke(path, with: .color(lace.color), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
            case "shade":
                context.fill(path, with: .color(.black.opacity(palette.isDark ? 0.28 : 0.09)))
            case "highlight":
                context.fill(path, with: .color(.white.opacity(palette.isDark ? 0.07 : 0.1)))
            case "seam":
                context.stroke(path, with: .color(palette.seam.color.opacity(palette.seamOpacity)), lineWidth: 0.8)
            case "crease":
                context.stroke(path, with: .color(palette.seam.color.opacity(palette.seamOpacity * 0.45)), style: StrokeStyle(lineWidth: 0.7, lineCap: .round))
            case "stitch":
                context.stroke(path, with: .color(palette.seam.color.opacity(palette.seamOpacity * 0.9)), style: StrokeStyle(lineWidth: 0.6, dash: [2, 1.6]))
            case "topstitch":
                let thread = style.thread ?? palette.seam
                context.stroke(path, with: .color(thread.color.opacity(style.thread == nil ? palette.seamOpacity : 0.9)), style: StrokeStyle(lineWidth: 0.75, dash: [2.2, 1.4]))
            case "button":
                context.fill(path, with: .color(palette.button.color))
                context.stroke(path, with: .color(palette.outline.color.opacity(0.7)), lineWidth: 0.6)
            case "hardware":
                context.fill(path, with: .linearGradient(
                    Gradient(colors: [Color(white: 0.82), Color(red: 0.6, green: 0.57, blue: 0.51)]),
                    startPoint: path.boundingRect.origin,
                    endPoint: CGPoint(x: path.boundingRect.maxX, y: path.boundingRect.maxY)
                ))
                context.stroke(path, with: .color(palette.outline.color.opacity(0.8)), lineWidth: 0.6)
            default:
                break
            }
        }
    }

    // MARK: Patterns

    private static func drawPattern(_ style: GarmentStyle, palette: Palette, options: Options, seed: UInt64, in context: inout GraphicsContext) {
        let box = GarmentTemplate.viewBox
        let accent = style.accents.first ?? (palette.isLight ? palette.base.darker(0.35) : palette.base.lighter(0.45))
        guard !style.kind.isShoe else { return }
        switch style.pattern {
        case .solid, .graphic:
            break
        case .stripe:
            let colors = style.accents.isEmpty ? [accent] : style.accents
            let period = options.stripeWidth + options.stripeGap
            var index = 0
            for offset in stride(from: 0.0, through: Double(options.vertical ? box.width : box.height), by: period) {
                let color = colors[index % colors.count].color.opacity(options.stripeWidth < 1.5 ? 0.7 : 0.95)
                let rect = options.vertical
                    ? CGRect(x: offset, y: 0, width: options.stripeWidth, height: box.height)
                    : CGRect(x: 0, y: offset, width: box.width, height: options.stripeWidth)
                context.fill(Path(rect), with: .color(color))
                index += 1
            }
        case .check:
            let band = options.vertical && options.stripeWidth < 1.5 ? 1.0 : 4.5
            let period = band < 1.5 ? 24.0 : 9.0
            let opacity = band < 1.5 ? 0.75 : 0.45
            for x in stride(from: 0.0, through: box.width, by: period) {
                context.fill(Path(CGRect(x: x, y: 0, width: band, height: box.height)), with: .color(accent.color.opacity(opacity)))
            }
            for y in stride(from: 0.0, through: box.height, by: period) {
                context.fill(Path(CGRect(x: 0, y: y, width: box.width, height: band)), with: .color(accent.color.opacity(opacity)))
            }
        case .plaid:
            let first = style.accents.first ?? accent
            let second = style.accents.dropFirst().first ?? palette.base.darker(0.4)
            let period = 34.0
            for start in stride(from: 0.0, through: max(box.width, box.height), by: period) {
                let bands: [(Double, Double, RGB, Double)] = [
                    (start, 10, first, 0.32),
                    (start + 21, 1.4, second, 0.7),
                    (start + 26, 5, palette.base.darker(0.35), 0.28),
                ]
                for (offset, width, color, opacity) in bands {
                    context.fill(Path(CGRect(x: offset, y: 0, width: width, height: box.height)), with: .color(color.color.opacity(opacity)))
                    context.fill(Path(CGRect(x: 0, y: offset, width: box.width, height: width)), with: .color(color.color.opacity(opacity)))
                }
            }
        case .heathered:
            speckle(in: &context, seed: seed, count: 2600, light: palette.base.lighter(0.35), dark: palette.base.darker(0.3), opacity: 0.35)
        case .textured:
            if style.texture == .none {
                speckle(in: &context, seed: seed, count: 1400, light: palette.base.lighter(0.25), dark: palette.base.darker(0.25), opacity: 0.22)
            }
        }
    }

    private static func drawTexture(_ texture: GarmentTexture, palette: Palette, seed: UInt64, in context: inout GraphicsContext) {
        let box = GarmentTemplate.viewBox
        let dark = palette.base.darker(0.45).color
        let light = palette.base.lighter(0.4).color
        switch texture {
        case .none:
            break
        case .rib:
            drawLines(in: &context, vertical: true, spacing: 3, width: 0.9, color: dark.opacity(0.22))
            drawLines(in: &context, vertical: true, spacing: 3, width: 0.5, color: light.opacity(0.12), offset: 1.5)
        case .knit:
            drawLines(in: &context, vertical: true, spacing: 3.4, width: 0.5, color: dark.opacity(0.1))
        case .waffle:
            drawLines(in: &context, vertical: true, spacing: 4.2, width: 0.7, color: dark.opacity(0.18))
            drawLines(in: &context, vertical: false, spacing: 4.2, width: 0.7, color: dark.opacity(0.18))
        case .pique:
            var dots = Path()
            for x in stride(from: 0.0, through: box.width, by: 2.4) {
                for y in stride(from: 0.0, through: box.height, by: 2.4) {
                    dots.addEllipse(in: CGRect(x: x, y: y, width: 0.7, height: 0.7))
                }
            }
            context.fill(dots, with: .color(dark.opacity(0.2)))
        case .corduroy:
            drawLines(in: &context, vertical: true, spacing: 2.8, width: 1.2, color: dark.opacity(0.2))
            drawLines(in: &context, vertical: true, spacing: 2.8, width: 0.5, color: light.opacity(0.12), offset: 1.6)
        case .twill:
            var lines = Path()
            for start in stride(from: -box.height, through: box.width, by: 2.4) {
                lines.move(to: CGPoint(x: start, y: box.height))
                lines.addLine(to: CGPoint(x: start + box.height, y: 0))
            }
            context.stroke(lines, with: .color((palette.isDark ? light : dark).opacity(0.1)), lineWidth: 0.6)
        case .linen:
            var generator = SeededGenerator(seed: seed)
            var slubs = Path()
            for _ in 0..<260 {
                let x = Double.random(in: 0...box.width, using: &generator)
                let y = Double.random(in: 0...box.height, using: &generator)
                slubs.addRect(CGRect(x: x, y: y, width: Double.random(in: 4...16, using: &generator), height: 0.45))
            }
            context.fill(slubs, with: .color(light.opacity(0.22)))
            drawLines(in: &context, vertical: false, spacing: 2.2, width: 0.35, color: dark.opacity(0.07))
        case .oxford, .woven:
            drawLines(in: &context, vertical: true, spacing: 1.8, width: 0.35, color: dark.opacity(0.06))
            drawLines(in: &context, vertical: false, spacing: 1.8, width: 0.35, color: light.opacity(0.08))
        case .fuzzy:
            speckle(in: &context, seed: seed, count: 3200, light: palette.base.lighter(0.3), dark: palette.base.darker(0.2), opacity: 0.25, size: 1.1)
        case .herringbone:
            var zigzag = Path()
            for x in stride(from: 0.0, through: box.width, by: 6) {
                for y in stride(from: 0.0, through: box.height, by: 4) {
                    zigzag.move(to: CGPoint(x: x, y: y))
                    zigzag.addLine(to: CGPoint(x: x + 3, y: y + 2))
                    zigzag.move(to: CGPoint(x: x + 3, y: y + 2))
                    zigzag.addLine(to: CGPoint(x: x + 6, y: y))
                }
            }
            context.stroke(zigzag, with: .color(dark.opacity(0.14)), lineWidth: 0.5)
        case .cable:
            var cables = Path()
            var dividers = Path()
            for cx in stride(from: 36.0, through: 210, by: 22) {
                for y in stride(from: 0.0, through: box.height, by: 14) {
                    cables.move(to: CGPoint(x: cx - 4, y: y))
                    cables.addCurve(to: CGPoint(x: cx + 4, y: y + 14), control1: CGPoint(x: cx - 4, y: y + 7), control2: CGPoint(x: cx + 4, y: y + 7))
                    cables.move(to: CGPoint(x: cx + 4, y: y))
                    cables.addCurve(to: CGPoint(x: cx - 4, y: y + 14), control1: CGPoint(x: cx + 4, y: y + 7), control2: CGPoint(x: cx - 4, y: y + 7))
                }
                dividers.move(to: CGPoint(x: cx + 11, y: 0))
                dividers.addLine(to: CGPoint(x: cx + 11, y: box.height))
            }
            context.stroke(cables, with: .color(dark.opacity(0.32)), lineWidth: 1.6)
            context.stroke(cables, with: .color(light.opacity(0.18)), lineWidth: 0.6)
            context.stroke(dividers, with: .color(dark.opacity(0.16)), lineWidth: 0.8)
            drawLines(in: &context, vertical: true, spacing: 3, width: 0.4, color: dark.opacity(0.08))
        }
    }

    private static func drawLines(in context: inout GraphicsContext, vertical: Bool, spacing: Double, width: Double, color: Color, offset: Double = 0) {
        let box = GarmentTemplate.viewBox
        var lines = Path()
        for position in stride(from: offset, through: vertical ? box.width : box.height, by: spacing) {
            if vertical {
                lines.move(to: CGPoint(x: position, y: 0))
                lines.addLine(to: CGPoint(x: position, y: box.height))
            } else {
                lines.move(to: CGPoint(x: 0, y: position))
                lines.addLine(to: CGPoint(x: box.width, y: position))
            }
        }
        context.stroke(lines, with: .color(color), lineWidth: width)
    }

    private static func speckle(in context: inout GraphicsContext, seed: UInt64, count: Int, light: RGB, dark: RGB, opacity: Double, size: Double = 0.7) {
        var generator = SeededGenerator(seed: seed)
        var lights = Path()
        var darks = Path()
        let box = GarmentTemplate.viewBox
        for index in 0..<count {
            let rect = CGRect(
                x: Double.random(in: 0...box.width, using: &generator),
                y: Double.random(in: 0...box.height, using: &generator),
                width: size,
                height: size * 0.6
            )
            if index.isMultiple(of: 2) { lights.addRect(rect) } else { darks.addRect(rect) }
        }
        context.fill(lights, with: .color(light.color.opacity(opacity)))
        context.fill(darks, with: .color(dark.color.opacity(opacity)))
    }

    // MARK: Colors

    private struct Palette {
        var base: RGB
        var outline: RGB
        var seam: RGB
        var seamOpacity: Double
        var inner: RGB
        var button: RGB
        var isDark: Bool
        var isLight: Bool

        init(_ style: GarmentStyle) {
            base = style.base
            isDark = base.luminance < 0.22
            isLight = base.luminance > 0.5
            outline = isDark ? RGB(r: 0.03, g: 0.03, b: 0.035) : base.darker(0.62)
            seam = isDark ? base.lighter(0.55) : base.darker(0.55)
            seamOpacity = isDark ? 0.45 : 0.6
            inner = isDark ? base.lighter(0.08) : base.darker(0.32)
            button = isLight ? base.darker(0.1) : base.lighter(0.3)
        }
    }

    private struct Options {
        var vertical: Bool
        var stripeWidth: Double
        var stripeGap: Double
        var texture: GarmentTexture

        init(_ attributes: [String: String]) {
            vertical = attributes["data-stripe"] != "horizontal"
            stripeWidth = Double(attributes["data-stripe-width"] ?? "") ?? 3
            stripeGap = Double(attributes["data-stripe-gap"] ?? "") ?? 8
            texture = GarmentTexture(rawValue: attributes["data-texture"] ?? "") ?? .none
        }
    }
}

struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
    }

    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}

/// A locally drawn, approximate representation of a garment, colored from its inventory attributes.
struct GarmentIllustration: View {
    let item: ClothingItem

    var body: some View {
        if let style = GarmentStyle(item: item),
           let name = style.kind.templateName,
           let template = GarmentTemplates.template(named: name) {
            let seed = item.id.uuidString.utf8.reduce(UInt64(1469598103934665603)) { ($0 ^ UInt64($1)) &* 1099511628211 }
            Canvas { context, size in
                GarmentRenderer.draw(template, style: style, seed: seed, in: &context, size: size)
            }
            .aspectRatio(GarmentTemplate.viewBox.width / GarmentTemplate.viewBox.height, contentMode: .fit)
            .accessibilityElement()
            .accessibilityLabel("Illustration of \(item.name)")
        } else {
            VStack(spacing: RotationSpace.xs) {
                Image(systemName: "hanger")
                    .font(.title2)
                Text("No illustration yet")
                    .font(.caption)
            }
            .foregroundStyle(RotationColor.tertiary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    static func isAvailable(for item: ClothingItem) -> Bool {
        GarmentStyle(item: item)?.kind.templateName != nil
    }
}
