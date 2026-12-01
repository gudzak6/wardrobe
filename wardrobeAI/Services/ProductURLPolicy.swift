import Foundation

enum ProductURLPolicy {
    enum Decision: Equatable {
        case allowed(URL)
        case rejected(String)
    }

    static func decide(_ raw: String) -> Decision {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 2048, let url = URL(string: trimmed), let host = url.host?.lowercased() else {
            return .rejected("Enter a product page link.")
        }
        let scheme = url.scheme?.lowercased() ?? ""
        guard scheme == "http" || scheme == "https" else { return .rejected("Use an http or https link.") }
        if url.user != nil || url.password != nil { return .rejected("Enter a product page link.") }
        if let port = url.port, port != 80 && port != 443 { return .rejected("Use an http or https link.") }
        let name = host.hasSuffix(".") ? String(host.dropLast()) : host
        if isBlockedName(name) || isBlockedAddress(name) {
            return .rejected("That link points at a private network.")
        }
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return .rejected("Enter a product page link.")
        }
        components.host = name
        components.fragment = nil
        guard let cleaned = components.url else { return .rejected("Enter a product page link.") }
        return .allowed(cleaned)
    }

    static func productLink(in payload: String) -> URL? {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        if case .allowed(let url) = decide(trimmed) { return url }
        guard let regex = try? NSRegularExpression(pattern: #"https?://[^\s<>]+"#, options: [.caseInsensitive]) else { return nil }
        let range = NSRange(trimmed.startIndex..., in: trimmed)
        guard let match = regex.firstMatch(in: trimmed, range: range), let found = Range(match.range, in: trimmed) else { return nil }
        var candidate = String(trimmed[found])
        while let last = candidate.last, ".,);".contains(last) { candidate.removeLast() }
        if case .allowed(let url) = decide(candidate) { return url }
        return nil
    }

    static func canonical(_ url: URL) -> String {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return url.absoluteString }
        components.fragment = nil
        if let host = components.host { components.host = host.lowercased() }
        return components.string ?? url.absoluteString
    }

    private static func isBlockedName(_ host: String) -> Bool {
        if host.allSatisfy(\.isNumber) { return true }
        if host == "localhost" || host == "localhost.localdomain" || host == "metadata.google.internal" { return true }
        return [".local", ".localhost", ".localdomain", ".internal", ".home.arpa"].contains { suffix in
            host.hasSuffix(suffix) || host == String(suffix.dropFirst())
        }
    }

    private static func isBlockedAddress(_ host: String) -> Bool {
        let value = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]")).lowercased()
        if value.contains(":") { return isPrivateIPv6(value) }
        if value.allSatisfy({ $0.isNumber || $0 == "." }) { return !isIPv4(value) || isPrivateIPv4(value) }
        return false
    }

    private static func isIPv4(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        return parts.allSatisfy { part in
            guard let number = Int(part), part.count <= 3, number <= 255 else { return false }
            return part == "0" || !part.hasPrefix("0")
        }
    }

    private static func isPrivateIPv4(_ host: String) -> Bool {
        guard isIPv4(host) else { return true }
        let parts = host.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return true }
        let a = parts[0]
        let b = parts[1]
        let c = parts[2]
        if a == 0 || a == 10 || a == 127 { return true }
        if a == 169 && b == 254 { return true }
        if a == 172 && (16...31).contains(b) { return true }
        if a == 192 && b == 168 { return true }
        if a == 100 && (64...127).contains(b) { return true }
        if a == 192 && b == 0 && (c == 0 || c == 2) { return true }
        if a == 198 && (b == 18 || b == 19) { return true }
        if a == 198 && b == 51 && c == 100 { return true }
        if a == 203 && b == 0 && c == 113 { return true }
        if a >= 224 { return true }
        return false
    }

    private static func isPrivateIPv6(_ host: String) -> Bool {
        if host == "::1" || host == "::" { return true }
        let head = host.split(separator: ":").first.map(String.init) ?? ""
        if head.hasPrefix("fc") || head.hasPrefix("fd") || head.hasPrefix("ff") { return true }
        if head.range(of: #"^fe[89ab]"#, options: .regularExpression) != nil { return true }
        if let range = host.range(of: #":ffff:(\d+\.\d+\.\d+\.\d+)$"#, options: .regularExpression) {
            let mapped = String(host[range]).split(separator: ":").last.map(String.init) ?? ""
            return isPrivateIPv4(mapped)
        }
        return false
    }
}
