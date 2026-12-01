import Foundation

struct ParsedImage: Identifiable, Equatable {
    var id: String { url.absoluteString }
    var url: URL
    var color: String?
}

struct ParsedProduct: Equatable {
    var name: String?
    var brand: String?
    var color: String?
    var description: String?
    var price: Double?
    var currency: String?
    var images: [ParsedImage]

    var hasUsefulDetail: Bool {
        let named = name?.isEmpty == false
        return named || !images.isEmpty
    }
}

enum ProductPageParser {
    static func parse(html: String, baseURL: URL) -> ParsedProduct {
        var product = ParsedProduct(name: nil, brand: nil, color: nil, description: nil, price: nil, currency: nil, images: [])
        let nodes = jsonLDNodes(in: html)
        var byID: [String: [String: Any]] = [:]
        for node in nodes {
            if let id = node["@id"] as? String {
                byID[id] = node
            }
        }
        for node in nodes where isProduct(types(of: node)) {
            fill(node, into: &product, ids: byID, baseURL: baseURL)
        }
        fillOpenGraph(html, into: &product, baseURL: baseURL)
        let hasSignal = !product.images.isEmpty || product.brand != nil || product.price != nil || product.description != nil
        if product.name == nil, hasSignal, let pageTitle = title(in: html) {
            let site = metaTags(in: html)["og:site_name"]?.first.flatMap { plain($0) }
            let named = stripSite(pageTitle, site: site)
            if !named.isEmpty, named.caseInsensitiveCompare(site ?? "") != .orderedSame {
                product.name = clipped(named, limit: 140)
            }
        }
        return product
    }

    private static func fill(_ node: [String: Any], into product: inout ParsedProduct, ids: [String: [String: Any]], baseURL: URL) {
        if product.name == nil { product.name = clipped(text(node["name"]), limit: 140) }
        if product.brand == nil { product.brand = clipped(brandName(node["brand"], ids: ids), limit: 80) }
        if product.color == nil { product.color = clipped(text(node["color"]), limit: 40) }
        if product.description == nil {
            let description = clipped(text(node["description"]), limit: 500)
            if description != product.name { product.description = description }
        }
        if product.price == nil { product.price = price(from: node["offers"]) }
        if product.currency == nil { product.currency = currency(from: node["offers"]) }
        let color = product.color
        for raw in imageValues(node["image"]) {
            addImage(raw, color: text(node["color"]) ?? color, to: &product, baseURL: baseURL)
        }
    }

    private static func fillOpenGraph(_ html: String, into product: inout ParsedProduct, baseURL: URL) {
        let meta = metaTags(in: html)
        func first(_ key: String) -> String? {
            meta[key]?.compactMap { clipped(plain($0), limit: 500) }.first { !$0.isEmpty }
        }
        if product.name == nil {
            let site = first("og:site_name")
            let title = stripSite(first("og:title") ?? "", site: site)
            if !title.isEmpty, title.caseInsensitiveCompare(site ?? "") != .orderedSame {
                product.name = clipped(title, limit: 140)
            }
        }
        if product.brand == nil { product.brand = clipped(first("product:brand"), limit: 80) }
        if product.color == nil { product.color = clipped(first("product:color"), limit: 40) }
        if product.description == nil {
            let description = first("og:description")
            if description != product.name { product.description = clipped(description, limit: 500) }
        }
        if product.price == nil, let amount = first("product:price:amount") { product.price = decimal(amount) }
        if product.currency == nil { product.currency = clipped(first("product:price:currency"), limit: 8) }
        let color = product.color
        for key in ["og:image", "og:image:url", "og:image:secure_url"] {
            for raw in meta[key] ?? [] {
                addImage(raw, color: color, to: &product, baseURL: baseURL)
            }
        }
    }

    private static func addImage(_ raw: String, color: String?, to product: inout ParsedProduct, baseURL: URL) {
        guard product.images.count < 8, let url = resolve(raw, base: baseURL) else { return }
        guard case .allowed(let safe) = ProductURLPolicy.decide(url.absoluteString) else { return }
        if safe.path.lowercased().hasSuffix(".svg") { return }
        if let index = product.images.firstIndex(where: { $0.url.absoluteString == safe.absoluteString }) {
            if product.images[index].color == nil { product.images[index].color = color }
            return
        }
        product.images.append(ParsedImage(url: safe, color: color))
    }

    private static func resolve(_ raw: String, base: URL) -> URL? {
        var value = decodeEntities(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !value.hasPrefix("data:") else { return nil }
        if value.hasPrefix("//") { value = "https:" + value }
        return URL(string: value, relativeTo: base)?.absoluteURL
    }

    private static func jsonLDNodes(in html: String) -> [[String: Any]] {
        guard let regex = try? NSRegularExpression(
            pattern: #"<script\b[^>]*type\s*=\s*["']application/ld\+json[^"']*["'][^>]*>(.*?)</script>"#,
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ) else { return [] }
        let range = NSRange(html.startIndex..., in: html)
        var nodes: [[String: Any]] = []
        for match in regex.matches(in: html, range: range) {
            guard let bodyRange = Range(match.range(at: 1), in: html) else { continue }
            var body = String(html[bodyRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            if body.hasPrefix("<!--") { body = body.dropFirst(4).trimmingCharacters(in: .whitespacesAndNewlines) }
            if body.hasSuffix("-->") { body = body.dropLast(3).trimmingCharacters(in: .whitespacesAndNewlines) }
            guard let json = jsonObject(body) else { continue }
            walk(json, into: &nodes)
        }
        return nodes
    }

    private static func jsonObject(_ body: String) -> Any? {
        if let data = body.data(using: .utf8), let json = try? JSONSerialization.jsonObject(with: data) {
            return json
        }
        let decoded = decodeEntities(body)
        guard let data = decoded.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    private static func walk(_ json: Any, into nodes: inout [[String: Any]]) {
        switch json {
        case let object as [String: Any]:
            if object["@type"] != nil || object["@id"] != nil { nodes.append(object) }
            for value in object.values { walk(value, into: &nodes) }
        case let list as [Any]:
            for value in list { walk(value, into: &nodes) }
        default:
            break
        }
    }

    private static func types(of node: [String: Any]) -> [String] {
        switch node["@type"] {
        case let value as String: [value]
        case let values as [String]: values
        case let values as [Any]: values.compactMap { $0 as? String }
        default: []
        }
    }

    private static func isProduct(_ types: [String]) -> Bool {
        types.contains { type in
            let name = type.split(separator: "/").last.map(String.init)?.lowercased() ?? type.lowercased()
            return name == "product" || name == "productgroup" || name == "individualproduct"
        }
    }

    private static func brandName(_ value: Any?, ids: [String: [String: Any]]) -> String? {
        switch value {
        case let name as String:
            if name.hasPrefix("http") || name.hasPrefix("#") || name.hasPrefix("/") {
                return ids[name].flatMap { text($0["name"]) }
            }
            return text(name)
        case let object as [String: Any]:
            if let name = text(object["name"]) { return name }
            if let id = object["@id"] as? String { return ids[id].flatMap { text($0["name"]) } }
            return nil
        default:
            return nil
        }
    }

    private static func imageValues(_ value: Any?) -> [String] {
        switch value {
        case let url as String:
            [url]
        case let object as [String: Any]:
            if let url = object["url"] as? String ?? object["contentUrl"] as? String { [url] } else { [] }
        case let list as [Any]:
            list.flatMap { imageValues($0) }
        default:
            []
        }
    }

    private static func price(from value: Any?) -> Double? {
        switch value {
        case let list as [Any]:
            list.compactMap { price(from: $0) }.first
        case let object as [String: Any]:
            decimalValue(object["price"] ?? object["lowPrice"])
        default:
            decimalValue(value)
        }
    }

    private static func currency(from value: Any?) -> String? {
        switch value {
        case let list as [Any]:
            list.compactMap { currency(from: $0) }.first
        case let object as [String: Any]:
            clipped(text(object["priceCurrency"]), limit: 8)
        default:
            nil
        }
    }

    private static func decimalValue(_ value: Any?) -> Double? {
        switch value {
        case let number as NSNumber:
            let amount = number.doubleValue
            return amount >= 0 && amount < 100_000 ? amount : nil
        case let string as String:
            return decimal(string)
        default:
            return nil
        }
    }

    static func decimal(_ raw: String) -> Double? {
        var value = raw.replacingOccurrences(of: "[^0-9.,]", with: "", options: .regularExpression)
        guard !value.isEmpty else { return nil }
        let hasDot = value.contains(".")
        let hasComma = value.contains(",")
        if hasDot && hasComma {
            if let dot = value.lastIndex(of: "."), let comma = value.lastIndex(of: ",") {
                if dot > comma {
                    value = value.replacingOccurrences(of: ",", with: "")
                } else {
                    value = value.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
                }
            }
        } else if hasComma {
            let parts = value.split(separator: ",", omittingEmptySubsequences: false)
            if parts.count == 2, parts[1].count == 2 {
                value = value.replacingOccurrences(of: ",", with: ".")
            } else {
                value = value.replacingOccurrences(of: ",", with: "")
            }
        }
        guard let amount = Double(value), amount >= 0, amount < 100_000 else { return nil }
        return amount
    }

    private static func metaTags(in html: String) -> [String: [String]] {
        guard let regex = try? NSRegularExpression(pattern: #"<meta\s+[^>]*>"#, options: [.caseInsensitive]) else { return [:] }
        let range = NSRange(html.startIndex..., in: html)
        var tags: [String: [String]] = [:]
        for match in regex.matches(in: html, range: range) {
            guard let tagRange = Range(match.range, in: html) else { continue }
            let attributes = attributes(in: String(html[tagRange]))
            let key = (attributes["property"] ?? attributes["name"] ?? "").lowercased()
            guard !key.isEmpty, let content = attributes["content"], !content.isEmpty else { continue }
            tags[key, default: []].append(content)
        }
        return tags
    }

    private static func attributes(in tag: String) -> [String: String] {
        guard let regex = try? NSRegularExpression(
            pattern: #"([:\w-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')"#,
            options: [.caseInsensitive]
        ) else { return [:] }
        let range = NSRange(tag.startIndex..., in: tag)
        var values: [String: String] = [:]
        for match in regex.matches(in: tag, range: range) {
            guard let keyRange = Range(match.range(at: 1), in: tag) else { continue }
            let valueRange = Range(match.range(at: 2), in: tag) ?? Range(match.range(at: 3), in: tag)
            guard let valueRange else { continue }
            values[String(tag[keyRange]).lowercased()] = String(tag[valueRange])
        }
        return values
    }

    private static func title(in html: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: #"<title[^>]*>(.*?)</title>"#,
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ) else { return nil }
        let range = NSRange(html.startIndex..., in: html)
        guard let match = regex.firstMatch(in: html, range: range), let body = Range(match.range(at: 1), in: html) else { return nil }
        return plain(String(html[body]))
    }

    private static func stripSite(_ title: String, site: String?) -> String {
        guard let site, !site.isEmpty else { return title }
        var name = title
        for separator in [" | ", " – ", " — ", " - "] {
            let suffix = separator + site
            if name.hasSuffix(suffix) {
                name = String(name.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces)
            }
        }
        return name
    }

    private static func text(_ value: Any?) -> String? {
        switch value {
        case let string as String:
            let cleaned = plain(string)
            return cleaned.isEmpty || cleaned.lowercased() == "null" ? nil : cleaned
        default:
            return nil
        }
    }

    private static func plain(_ raw: String) -> String {
        var text = decodeEntities(raw)
        text = text.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
        text = decodeEntities(text)
        text = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func clipped(_ value: String?, limit: Int) -> String? {
        guard let value, !value.isEmpty else { return nil }
        if value.count <= limit { return value }
        return String(value.prefix(limit)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeEntities(_ text: String) -> String {
        var result = text
        let named = ["&amp;": "&", "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&lt;": "<", "&gt;": ">", "&nbsp;": " "]
        for (entity, value) in named {
            result = result.replacingOccurrences(of: entity, with: value)
        }
        guard let regex = try? NSRegularExpression(pattern: #"&#(x?[0-9a-fA-F]+);"#) else { return result }
        let matches = regex.matches(in: result, range: NSRange(result.startIndex..., in: result))
        for match in matches.reversed() {
            guard let tokenRange = Range(match.range(at: 1), in: result), let whole = Range(match.range, in: result) else { continue }
            let token = String(result[tokenRange])
            let scalar: UInt32? = token.lowercased().hasPrefix("x")
                ? UInt32(token.dropFirst(), radix: 16)
                : UInt32(token)
            if let scalar, let unicode = UnicodeScalar(scalar) {
                result.replaceSubrange(whole, with: String(unicode))
            }
        }
        return result
    }
}
