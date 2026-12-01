import Foundation
import Supabase
import UIKit

enum ProductImportMode {
    case add
    case replace
}

enum ProductImportOutcome: Equatable {
    case ready(ParsedProduct, URL)
    case unavailable(String)
    case rejected(String)
    case needsAccount(String)
}

enum ProductImportService {
    static let unavailableMessage = "Automatic import isn't available for this retailer."

    static func importPage(_ raw: String) async -> ProductImportOutcome {
        let url: URL
        switch ProductURLPolicy.decide(raw) {
        case .rejected(let message):
            return .rejected(message)
        case .allowed(let allowed):
            url = allowed
        }
        if blocked.contains(ProductURLPolicy.canonical(url)) {
            return .unavailable(unavailableMessage)
        }
        guard RotationSupabase.client != nil else {
            return .needsAccount("Product import needs the wardrobe service. You can still add a screenshot.")
        }
        guard let client = RotationSupabase.client, await GeminiGateway.hasSession(client) else {
            return .needsAccount("Sign in from Profile to import a product link. You can still add a screenshot.")
        }
        do {
            let envelope: ImportEnvelope = try await client.functions.invoke(
                "import-product",
                options: FunctionInvokeOptions(body: ImportRequest(url: url.absoluteString, kind: "page"))
            )
            switch envelope.outcome {
            case "html":
                guard let html = envelope.html, let final = URL(string: envelope.finalURL ?? url.absoluteString) else {
                    noteUnavailable(url, final: nil)
                    return .unavailable("Automatic import isn't available for this page.")
                }
                let parsed = ProductPageParser.parse(html: html, baseURL: final)
                guard parsed.hasUsefulDetail else {
                    noteUnavailable(url, final: final)
                    return .unavailable("Automatic import isn't available for this page.")
                }
                return .ready(parsed, final)
            case "rejected":
                return .rejected(envelope.reason ?? "Enter a product page link.")
            default:
                noteUnavailable(url, final: envelope.finalURL.flatMap(URL.init(string:)))
                return .unavailable(envelope.reason ?? unavailableMessage)
            }
        } catch {
            return .rejected("This link could not be opened.")
        }
    }

    static func download(_ url: URL) async -> UIImage? {
        let key = url.absoluteString
        if let cached = images[key] { return cached }
        if failedImages.contains(key) { return nil }
        guard case .allowed = ProductURLPolicy.decide(url.absoluteString) else { return nil }
        guard let client = RotationSupabase.client, await GeminiGateway.hasSession(client) else { return nil }
        do {
            let envelope: ImportEnvelope = try await client.functions.invoke(
                "import-product",
                options: FunctionInvokeOptions(body: ImportRequest(url: url.absoluteString, kind: "image"))
            )
            guard envelope.outcome == "image", let encoded = envelope.imageBase64, let data = Data(base64Encoded: encoded), let image = UIImage(data: data) else {
                failedImages.insert(key)
                return nil
            }
            let scaled = scaledDown(image)
            remember(scaled, for: key)
            return scaled
        } catch {
            return nil
        }
    }

    static func noteUnavailable(_ url: URL, final: URL?) {
        blocked.insert(ProductURLPolicy.canonical(url))
        if let final { blocked.insert(ProductURLPolicy.canonical(final)) }
    }

    static func resetForTests() {
        blocked.removeAll()
        images.removeAll()
        failedImages.removeAll()
    }

    private static var blocked: Set<String> = []
    private static var images: [String: UIImage] = [:]
    private static var failedImages: Set<String> = []

    private static func remember(_ image: UIImage, for key: String) {
        if images.count > 16 { images.removeAll() }
        images[key] = image
    }

    private static func scaledDown(_ image: UIImage) -> UIImage {
        let maxSide: CGFloat = 1600
        let longest = max(image.size.width, image.size.height)
        let scale = min(1, maxSide / max(longest, 1))
        let size = CGSize(width: max(image.size.width * scale, 1), height: max(image.size.height * scale, 1))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

enum ImportedClothing {
    static func draft(source: ClothingSource, url: URL?, product: ParsedProduct?, color: String?) -> ClothingItem {
        var item = ClothingItem.draft(source: source)
        item.productURL = url?.absoluteString
        guard let product else { return item }
        if let name = product.name, !name.isEmpty { item.name = name }
        item.brand = product.brand
        item.primaryColor = color ?? product.color
        item.visualDescription = product.description
        item.purchasePrice = product.price
        return item
    }
}

enum ProductImageReplacement {
    static func applying(imagePath: String, productURL: String, to item: ClothingItem) -> ClothingItem {
        var copy = item
        if copy.originalImage == nil {
            copy.originalImage = copy.imagePath ?? copy.imageFilename
        }
        copy.imagePath = imagePath
        let trimmed = productURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { copy.productURL = trimmed }
        return copy
    }
}

private struct ImportRequest: Encodable {
    var url: String
    var kind: String
}

private struct ImportEnvelope: Decodable {
    var outcome: String
    var finalURL: String?
    var html: String?
    var reason: String?
    var mimeType: String?
    var imageBase64: String?
}
