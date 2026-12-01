import Foundation
import UIKit
import Vision

enum DeviceProductFetch {
    static func load(_ url: URL) async -> ProspectiveProduct? {
        if let page = await html(from: url), !isChallenge(page.html) {
            let parsed = ProductPageParser.parse(html: page.html, baseURL: page.finalURL)
            if parsed.hasUsefulDetail, !isBlockPage(parsed) {
                return ProspectiveProduct(parsed: parsed, pageURL: page.finalURL)
            }
        }
        return ProductLinkIdentity.product(from: url)
    }

    private static func html(from url: URL) async -> (html: String, finalURL: URL)? {
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 18_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Mobile/15E148 Safari/604.1",
            forHTTPHeaderField: "User-Agent"
        )
        request.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            guard let final = http.url, case .allowed = ProductURLPolicy.decide(final.absoluteString) else { return nil }
            let type = http.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
            guard type.isEmpty || type.contains("text/html") || type.contains("application/xhtml") else { return nil }
            let prefix = data.prefix(800_000)
            guard let html = String(data: prefix, encoding: .utf8), html.lowercased().contains("<html") || html.lowercased().contains("<!doctype") else {
                return nil
            }
            return (html, final)
        } catch {
            return nil
        }
    }

    private static func isBlockPage(_ product: ParsedProduct) -> Bool {
        let name = product.name?.lowercased() ?? ""
        return ["access denied", "just a moment", "attention required", "robot check", "client challenge"].contains { name.contains($0) }
    }

    private static func isChallenge(_ html: String) -> Bool {
        let lower = html.lowercased()
        return lower.contains("client challenge")
            || lower.contains("enable javascript to proceed")
            || lower.contains("just a moment")
            || lower.contains("attention required")
    }
}

enum ProductLinkIdentity {
    static func product(from url: URL) -> ProspectiveProduct? {
        guard let name = displayName(from: url) else { return nil }
        let classified = GarmentName.classify(name)
        return ProspectiveProduct(
            name: name,
            brand: brand(host: url.host),
            category: classified?.category,
            subcategory: classified?.subcategory,
            productURL: url.absoluteString,
            recoveredFromLink: true
        )
    }

    static func displayName(from url: URL) -> String? {
        let parts = url.path.split(separator: "/").map(String.init)
        guard !parts.isEmpty else { return nil }
        let slug: String
        let productPath: Bool
        if let index = parts.lastIndex(where: { $0.caseInsensitiveCompare("p") == .orderedSame }), index + 1 < parts.count {
            slug = parts[index + 1]
            productPath = true
        } else {
            slug = parts[parts.count - 1]
            productPath = false
        }
        let stem = slug.replacingOccurrences(of: ".html", with: "", options: .caseInsensitive)
        var tokens = stem.split { $0 == "-" || $0 == "_" }.map(String.init)
        let trailingID = tokens.last?.allSatisfy(\.isNumber) == true && (tokens.last?.count ?? 0) >= 5
        guard productPath || trailingID else { return nil }
        if trailingID { tokens.removeLast() }
        let words = tokens.filter { token in token.count >= 2 && token.contains(where: \.isLetter) }
        guard words.count >= 2 else { return nil }
        let name = words.map { word in
            word.prefix(1).uppercased() + word.dropFirst().lowercased()
        }.joined(separator: " ")
        guard name.count >= 5, name.count <= 140 else { return nil }
        return name
    }

    private static func brand(host: String?) -> String {
        let host = host?.lowercased() ?? ""
        if host.contains("hollister") { return "Hollister" }
        if host.contains("abercrombie") { return "Abercrombie & Fitch" }
        return ""
    }
}

enum ShoppingPhotoText {
    static func product(from lines: [String]) -> ProspectiveProduct? {
        guard let name = title(from: lines) else { return nil }
        let classified = GarmentName.classify(name)
        return ProspectiveProduct(
            name: name,
            price: price(in: lines),
            category: classified?.category,
            subcategory: classified?.subcategory,
            color: color(in: lines) ?? ""
        )
    }

    static func title(from lines: [String]) -> String? {
        let candidates = lines.compactMap { line -> String? in
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 6, trimmed.count <= 80, GarmentName.classify(trimmed) != nil else { return nil }
            let lower = trimmed.lowercased()
            let chrome = ["select size", "add to bag", "best seller", "size guide", "write a review"]
            if chrome.contains(where: { lower.contains($0) }) { return nil }
            return trimmed
        }
        return candidates.max { $0.count < $1.count }
    }

    private static func color(in lines: [String]) -> String? {
        let names = ["rinse", "indigo", "dark wash", "light wash", "medium wash", "navy", "black", "white", "gray", "grey", "blue", "brown", "khaki", "olive", "cream", "beige", "tan"]
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = trimmed.lowercased()
            guard trimmed.count <= 24, GarmentName.classify(trimmed) == nil else { continue }
            if names.contains(where: { lower == $0 }) { return trimmed }
        }
        return nil
    }

    private static func price(in lines: [String]) -> Double? {
        guard let regex = try? NSRegularExpression(pattern: #"\$\s*(\d{1,4}(?:\.\d{2})?)"#) else { return nil }
        for line in lines {
            let range = NSRange(line.startIndex..., in: line)
            guard let match = regex.firstMatch(in: line, range: range), match.numberOfRanges > 1,
                  let amount = Range(match.range(at: 1), in: line) else { continue }
            return Double(line[amount])
        }
        return nil
    }

    static func lines(in image: UIImage) -> [String] {
        guard let cgImage = image.cgImage else { return [] }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation(of: image))
        try? handler.perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    }

    private static func orientation(of image: UIImage) -> CGImagePropertyOrientation {
        switch image.imageOrientation {
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        case .upMirrored: .upMirrored
        case .downMirrored: .downMirrored
        case .leftMirrored: .leftMirrored
        case .rightMirrored: .rightMirrored
        @unknown default: .up
        }
    }
}

enum GarmentName {
    static func classify(_ value: String) -> (category: ClothingCategory, subcategory: ClothingSubcategory)? {
        let patterns: [(String, ClothingCategory, ClothingSubcategory)] = [
            (#"t-?\s*shirts?|\btees?\b"#, .tops, .tShirt),
            (#"\bpolos?\b"#, .tops, .polo),
            (#"sweatshirts?|hoodies?"#, .tops, .sweatshirt),
            (#"sweaters?|cardigans?"#, .tops, .sweater),
            (#"henleys?"#, .tops, .henley),
            (#"button[-\s]?downs?|oxfords?"#, .tops, .buttonDown),
            (#"jeans?"#, .bottoms, .jeans),
            (#"chinos?"#, .bottoms, .chinos),
            (#"trousers?|\bpants?\b|shorts?"#, .bottoms, .trousers),
            (#"blazers?"#, .outerwear, .blazer),
            (#"coats?"#, .outerwear, .coat),
            (#"jackets?|overshirts?"#, .outerwear, .jacket),
            (#"sneakers?"#, .shoes, .sneakers),
            (#"loafers?"#, .shoes, .loafers),
            (#"boots?"#, .shoes, .boots),
            (#"\bshirts?\b"#, .tops, .buttonDown)
        ]
        for (pattern, category, subcategory) in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let range = NSRange(value.startIndex..., in: value)
            if regex.firstMatch(in: value, range: range) != nil {
                return (category, subcategory)
            }
        }
        return nil
    }
}

private extension ProspectiveProduct {
    init(parsed: ParsedProduct, pageURL: URL) {
        let named = parsed.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let classified = GarmentName.classify(named)
        let color = parsed.color ?? parsed.images.compactMap(\.color).first(where: { !$0.isEmpty })
        let variants = parsed.images.compactMap { image -> ProductVariantChoice? in
            guard parsed.images.count > 1 else { return nil }
            return ProductVariantChoice(color: image.color, name: nil, imageURL: image.url.absoluteString)
        }
        self.init(
            name: named,
            brand: parsed.brand?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            price: parsed.price,
            currency: parsed.currency,
            imageURL: parsed.images.first?.url.absoluteString,
            summary: parsed.description?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            category: classified?.category,
            subcategory: classified?.subcategory,
            color: color ?? "",
            material: "",
            fit: "",
            silhouette: "",
            styleTags: [],
            formality: nil,
            productURL: pageURL.absoluteString,
            variants: variants
        )
    }
}
