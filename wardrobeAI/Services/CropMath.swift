import UIKit

enum CropMath {
    static func clamped(_ unit: CGRect) -> CGRect {
        let width = min(max(unit.width, 0.12), 1)
        let height = min(max(unit.height, 0.12), 1)
        let x = min(max(unit.origin.x, 0), 1 - width)
        let y = min(max(unit.origin.y, 0), 1 - height)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    static func pixelRect(pixelSize: CGSize, unit: CGRect) -> CGRect? {
        let unit = clamped(unit)
        guard pixelSize.width >= 8, pixelSize.height >= 8 else { return nil }
        let rect = CGRect(
            x: unit.origin.x * pixelSize.width,
            y: unit.origin.y * pixelSize.height,
            width: unit.width * pixelSize.width,
            height: unit.height * pixelSize.height
        ).integral
        let clipped = rect.intersection(CGRect(origin: .zero, size: pixelSize))
        guard clipped.width >= 8, clipped.height >= 8 else { return nil }
        return clipped
    }

    static func crop(_ image: UIImage, unit: CGRect) -> UIImage? {
        let upright = redrawn(image)
        guard let cg = upright.cgImage else { return nil }
        let pixelSize = CGSize(width: cg.width, height: cg.height)
        guard let rect = pixelRect(pixelSize: pixelSize, unit: unit), let part = cg.cropping(to: rect) else { return nil }
        return UIImage(cgImage: part, scale: 1, orientation: .up)
    }

    private static func redrawn(_ image: UIImage) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        format.opaque = false
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }
}
