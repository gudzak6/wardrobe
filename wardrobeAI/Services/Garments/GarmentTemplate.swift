import Foundation
import SwiftUI

/// A garment drawing loaded from an SVG file in `Resources/Garments`.
/// Shapes carry a role class (body, trim, rib, inner, shade, highlight, seam, crease, stitch,
/// topstitch, button, hardware) and an optional `data-when` condition such as `sleeve=short` or
/// `neck=mock;closure=zip`, which is matched against the garment's traits.
struct GarmentTemplate {
    struct Shape {
        var role: String
        var path: Path
        var conditions: [String: Set<String>]

        func applies(to traits: [String: String]) -> Bool {
            conditions.allSatisfy { key, allowed in allowed.contains(traits[key] ?? "") }
        }
    }

    var name: String
    var shapes: [Shape]
    var attributes: [String: String]

    static let viewBox = CGRect(x: 0, y: 0, width: 240, height: 300)

    func shapes(for traits: [String: String]) -> [Shape] {
        shapes.filter { $0.applies(to: traits) }
    }
}

enum GarmentTemplates {
    private static var cache: [String: GarmentTemplate] = [:]

    static func template(named name: String) -> GarmentTemplate? {
        if let cached = cache[name] { return cached }
        let url = Bundle.main.url(forResource: name, withExtension: "svg", subdirectory: "Garments")
            ?? Bundle.main.url(forResource: name, withExtension: "svg")
        guard let url, let data = try? Data(contentsOf: url), let template = SVGTemplateParser.parse(data, name: name) else {
            return nil
        }
        cache[name] = template
        return template
    }
}

nonisolated final class SVGTemplateParser: NSObject, XMLParserDelegate {
    private struct Group {
        var id: String?
        var conditions: [String: Set<String>]
        var shapes: [GarmentTemplate.Shape] = []
    }

    private var shapes: [GarmentTemplate.Shape] = []
    private var byID: [String: [GarmentTemplate.Shape]] = [:]
    private var groups: [Group] = []
    private var attributes: [String: String] = [:]

    static func parse(_ data: Data, name: String) -> GarmentTemplate? {
        let delegate = SVGTemplateParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse(), !delegate.shapes.isEmpty else { return nil }
        return GarmentTemplate(name: name, shapes: delegate.shapes, attributes: delegate.attributes)
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes attrs: [String: String]) {
        switch elementName {
        case "svg":
            attributes = attrs
        case "g":
            groups.append(Group(id: attrs["id"], conditions: Self.conditions(attrs["data-when"])))
        case "path":
            guard let d = attrs["d"] else { return }
            add(SVGPath.parse(d), attrs: attrs)
        case "circle":
            let cx = Double(attrs["cx"] ?? "") ?? 0
            let cy = Double(attrs["cy"] ?? "") ?? 0
            let r = Double(attrs["r"] ?? "") ?? 0
            add(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)), attrs: attrs)
        case "rect":
            let rect = CGRect(
                x: Double(attrs["x"] ?? "") ?? 0,
                y: Double(attrs["y"] ?? "") ?? 0,
                width: Double(attrs["width"] ?? "") ?? 0,
                height: Double(attrs["height"] ?? "") ?? 0
            )
            let radius = Double(attrs["rx"] ?? "") ?? 0
            add(Path(roundedRect: rect, cornerRadius: radius), attrs: attrs)
        case "use":
            guard let reference = (attrs["href"] ?? attrs["xlink:href"])?.trimmingCharacters(in: CharacterSet(charactersIn: "#")),
                  let source = byID[reference] else { return }
            let transform = Self.transform(attrs["transform"])
            let extra = Self.conditions(attrs["data-when"])
            for shape in source {
                var copy = shape
                copy.path = shape.path.applying(transform)
                copy.conditions.merge(extra) { $0.intersection($1) }
                append(copy, id: nil)
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        guard elementName == "g", let group = groups.popLast() else { return }
        if let id = group.id { byID[id] = group.shapes }
    }

    private func add(_ path: Path, attrs: [String: String]) {
        var conditions = Self.conditions(attrs["data-when"])
        for group in groups {
            conditions.merge(group.conditions) { $0.intersection($1) }
        }
        let role = attrs["class"]?.split(separator: " ").first.map(String.init) ?? "body"
        append(GarmentTemplate.Shape(role: role, path: path, conditions: conditions), id: attrs["id"])
    }

    private func append(_ shape: GarmentTemplate.Shape, id: String?) {
        shapes.append(shape)
        if let id { byID[id] = [shape] }
        for index in groups.indices { groups[index].shapes.append(shape) }
    }

    private static func conditions(_ value: String?) -> [String: Set<String>] {
        guard let value, !value.isEmpty else { return [:] }
        var result: [String: Set<String>] = [:]
        for clause in value.split(separator: ";") {
            let parts = clause.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2 else { continue }
            result[parts[0]] = Set(parts[1].split(separator: "|").map(String.init))
        }
        return result
    }

    /// Supports `matrix(a b c d e f)`, which the templates use for mirrored halves.
    private static func transform(_ value: String?) -> CGAffineTransform {
        guard let value, let open = value.firstIndex(of: "("), let close = value.firstIndex(of: ")") else { return .identity }
        let numbers = value[value.index(after: open)..<close]
            .split(whereSeparator: { $0 == " " || $0 == "," })
            .compactMap { Double($0) }
        guard value.hasPrefix("matrix"), numbers.count == 6 else { return .identity }
        return CGAffineTransform(a: numbers[0], b: numbers[1], c: numbers[2], d: numbers[3], tx: numbers[4], ty: numbers[5])
    }
}

/// Parses SVG path data with the M, L, H, V, C, S, Q, and Z commands, absolute or relative.
nonisolated enum SVGPath {
    static func parse(_ data: String) -> Path {
        var tokens = Tokenizer(data)
        var path = Path()
        var current = CGPoint.zero
        var start = CGPoint.zero
        var lastControl: CGPoint?
        var command: Character = "M"

        while let next = tokens.peekCommand() ?? (tokens.hasNumber ? command : nil) {
            if tokens.peekCommand() != nil { tokens.consumeCommand() }
            command = next
            let relative = command.isLowercase
            func point() -> CGPoint? {
                guard let x = tokens.number(), let y = tokens.number() else { return nil }
                return relative ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
            }
            switch command.uppercased().first! {
            case "M":
                guard let p = point() else { return path }
                path.move(to: p)
                current = p
                start = p
                lastControl = nil
                command = relative ? "l" : "L"
            case "L":
                guard let p = point() else { return path }
                path.addLine(to: p)
                current = p
                lastControl = nil
            case "H":
                guard let x = tokens.number() else { return path }
                current = CGPoint(x: relative ? current.x + x : x, y: current.y)
                path.addLine(to: current)
                lastControl = nil
            case "V":
                guard let y = tokens.number() else { return path }
                current = CGPoint(x: current.x, y: relative ? current.y + y : y)
                path.addLine(to: current)
                lastControl = nil
            case "C":
                guard let c1 = point(), let c2 = point(), let p = point() else { return path }
                path.addCurve(to: p, control1: c1, control2: c2)
                lastControl = c2
                current = p
            case "S":
                let c1 = lastControl.map { CGPoint(x: 2 * current.x - $0.x, y: 2 * current.y - $0.y) } ?? current
                guard let c2 = point(), let p = point() else { return path }
                path.addCurve(to: p, control1: c1, control2: c2)
                lastControl = c2
                current = p
            case "Q":
                guard let c = point(), let p = point() else { return path }
                path.addQuadCurve(to: p, control: c)
                lastControl = c
                current = p
            case "Z":
                path.closeSubpath()
                current = start
                lastControl = nil
            default:
                return path
            }
        }
        return path
    }

    private struct Tokenizer {
        private let scalars: [Character]
        private var index = 0

        init(_ string: String) {
            scalars = Array(string)
        }

        private mutating func skipSeparators() {
            while index < scalars.count, scalars[index] == " " || scalars[index] == "," || scalars[index].isNewline || scalars[index] == "\t" {
                index += 1
            }
        }

        var hasNumber: Bool {
            var copy = self
            copy.skipSeparators()
            guard copy.index < copy.scalars.count else { return false }
            let c = copy.scalars[copy.index]
            return c.isNumber || c == "-" || c == "." || c == "+"
        }

        mutating func peekCommand() -> Character? {
            skipSeparators()
            guard index < scalars.count, scalars[index].isLetter, scalars[index] != "e", scalars[index] != "E" else { return nil }
            return scalars[index]
        }

        mutating func consumeCommand() {
            index += 1
        }

        mutating func number() -> Double? {
            skipSeparators()
            let begin = index
            var seenDot = false
            var seenExponent = false
            if index < scalars.count, scalars[index] == "-" || scalars[index] == "+" { index += 1 }
            while index < scalars.count {
                let c = scalars[index]
                if c.isNumber {
                    index += 1
                } else if c == ".", !seenDot, !seenExponent {
                    seenDot = true
                    index += 1
                } else if (c == "e" || c == "E"), !seenExponent {
                    seenExponent = true
                    index += 1
                    if index < scalars.count, scalars[index] == "-" || scalars[index] == "+" { index += 1 }
                } else {
                    break
                }
            }
            guard index > begin else { return nil }
            return Double(String(scalars[begin..<index]))
        }
    }
}
