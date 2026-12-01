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
        let name = "\(UUID().uuidString).jpg"
        try data.write(to: folder.appending(path: name), options: .atomic)
        return name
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
    private static let cache = NSCache<NSString, UIImage>()

    @MainActor
    static func image(filename: String?, relativePath: String?, imageStore: ImageStore?, maxPixel: CGFloat) -> UIImage? {
        let key = "\(filename ?? "")|\(relativePath ?? "")|\(Int(maxPixel))" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let url = imageStore?.fileURL(relativePath: relativePath) ?? BundleImages.url(for: filename)
        guard let url, let image = downsample(url: url, maxPixel: maxPixel) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    private static func downsample(url: URL, maxPixel: CGFloat) -> UIImage? {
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
