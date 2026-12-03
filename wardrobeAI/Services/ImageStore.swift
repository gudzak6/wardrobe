import ImageIO
import UIKit

@MainActor
final class ImageStore {
    private let folder: URL

    init() {
        let support = URL.applicationSupportDirectory.appending(path: "Rotation/Images", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        folder = support
    }

    func fileURL(relativePath: String?) -> URL? {
        guard let relativePath, !relativePath.isEmpty else { return nil }
        let url = folder.appending(path: relativePath)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func saveJPEG(_ image: UIImage) throws -> String {
        let prepared = Self.normalized(image, maxDimension: 2000)
        guard let data = prepared.jpegData(compressionQuality: 0.86) else {
            throw ImageStoreError.encodingFailed
        }
        return try write(data)
    }

    /// Writes a camera photo without decoding it at full resolution first.
    func saveDownsampledJPEG(_ data: Data, maxDimension: CGFloat = 1600) throws -> String {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else {
            throw ImageStoreError.encodingFailed
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxDimension
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw ImageStoreError.encodingFailed
        }
        return try saveJPEG(UIImage(cgImage: image))
    }

    private func write(_ data: Data) throws -> String {
        let name = "\(UUID().uuidString).jpg"
        try data.write(to: folder.appending(path: name), options: .atomic)
        return name
    }

    func remove(relativePath: String?) {
        guard let relativePath, !relativePath.isEmpty else { return }
        try? FileManager.default.removeItem(at: folder.appending(path: relativePath))
    }

    func removeAll() {
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
        for file in files {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private static func normalized(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let longest = max(image.size.width, image.size.height)
        let scale = min(1, maxDimension / max(longest, 1))
        let size = CGSize(width: max(image.size.width * scale, 1), height: max(image.size.height * scale, 1))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

enum ImageStoreError: Error {
    case encodingFailed
}

enum ClothingThumbnails {
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 36
        cache.totalCostLimit = 24 * 1024 * 1024
        return cache
    }()

    @MainActor
    static func image(filename: String?, relativePath: String?, imageStore: ImageStore?, maxPixel: CGFloat) -> UIImage? {
        let key = "\(filename ?? "")|\(relativePath ?? "")|\(Int(maxPixel))" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let url = imageStore?.fileURL(relativePath: relativePath)
            ?? (maxPixel <= 800 ? thumbnailURL(for: filename) : nil)
            ?? BundleImages.url(for: filename)
        guard let url, let image = downsample(url: url, maxPixel: maxPixel) else { return nil }
        let cost = image.cgImage.map { $0.width * $0.height * 4 } ?? 1
        cache.setObject(image, forKey: key, cost: cost)
        return image
    }

    /// `processed-<id>.png` has a matching `thumb-<id>.jpg` that is already small.
    private static func thumbnailURL(for filename: String?) -> URL? {
        guard let filename, filename.hasPrefix("processed-"), filename.lowercased().hasSuffix(".png") else { return nil }
        let stem = String(filename.dropFirst("processed-".count).dropLast(4))
        guard !stem.isEmpty else { return nil }
        return BundleImages.url(for: "thumb-\(stem).jpg")
    }

    private static func downsample(url: URL, maxPixel: CGFloat) -> UIImage? {
        autoreleasepool {
            let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
            guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel
            ]
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
            return UIImage(cgImage: image)
        }
    }
}
