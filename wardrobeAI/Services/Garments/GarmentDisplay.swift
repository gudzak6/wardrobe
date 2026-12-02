import Combine
import SwiftUI

enum GarmentDisplayMode: String, CaseIterable, Identifiable {
    case stock, cutout, original, illustration

    var id: String { rawValue }

    var title: String {
        switch self {
        case .stock: "Stock"
        case .cutout: "Cutout"
        case .original: "Photo"
        case .illustration: "Illustration"
        }
    }
}

enum GarmentDisplayContext {
    /// Grids, outfits, and suggestions.
    case browse
    /// A single piece viewed on its own, where the real photo belongs.
    case detail
}

/// Per-item choice of how a garment is shown. Only the choice is stored; photos are never altered.
@MainActor
final class GarmentDisplayPreferences: ObservableObject {
    static let shared = GarmentDisplayPreferences()

    @Published private var choices: [String: String]
    private let defaults: UserDefaults
    private static let key = "rotation.garmentDisplay.v1"
    private var availability: [String: Bool] = [:]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        choices = defaults.dictionary(forKey: Self.key) as? [String: String] ?? [:]
        preferStockOverEarlierPhotoChoice()
    }

    /// Pieces pinned to a personal photo or cutout before a stock photo existed should show the stock photo.
    /// A later choice of Photo or Cutout is kept. Pieces with no stock photo are left alone.
    private func preferStockOverEarlierPhotoChoice() {
        let migration = "rotation.garmentDisplay.preferStock.v3"
        guard !defaults.bool(forKey: migration) else { return }
        let personal: Set<String> = [GarmentDisplayMode.original.rawValue, GarmentDisplayMode.cutout.rawValue]
        for (id, mode) in choices where personal.contains(mode) {
            guard let uuid = UUID(uuidString: id), Self.stockFilenames[uuid] != nil else { continue }
            choices[id] = nil
        }
        defaults.set(choices, forKey: Self.key)
        defaults.set(true, forKey: migration)
    }

    func choice(for id: UUID) -> GarmentDisplayMode? {
        choices[id.uuidString].flatMap(GarmentDisplayMode.init(rawValue:))
    }

    func set(_ mode: GarmentDisplayMode?, for id: UUID) {
        choices[id.uuidString] = mode?.rawValue
        defaults.set(choices, forKey: Self.key)
    }

    func removeAll() {
        choices = [:]
        defaults.removeObject(forKey: Self.key)
    }

    /// Browsing shows the illustration when one can be drawn, except for pieces listed in
    /// `photo_items.json`, which keep their real photo everywhere. The detail view shows the
    /// user's choice when it can be shown, otherwise cutout, then photo, then illustration.
    func mode(for item: ClothingItem, context: GarmentDisplayContext = .detail) -> GarmentDisplayMode? {
        let available = modes(for: item)
        if let chosen = choice(for: item.id), available.contains(chosen) { return chosen }
        if available.contains(.stock) { return .stock }
        let prefersPhoto = Self.photoItemIDs.contains(item.id) && available.contains { $0 != .illustration }
        if context == .browse, !prefersPhoto, available.contains(.illustration) { return .illustration }
        return available.first
    }

    static let stockFilenames: [UUID: String] = {
        struct Manifest: Decodable {
            struct Entry: Decodable { var itemId: String; var filename: String }
            var items: [Entry]
        }
        let url = Bundle.main.url(forResource: "stock_items", withExtension: "json", subdirectory: "Resources/Wardrobe")
            ?? Bundle.main.url(forResource: "stock_items", withExtension: "json")
        guard let url, let data = try? Data(contentsOf: url),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data) else { return [:] }
        return Dictionary(uniqueKeysWithValues: manifest.items.compactMap { entry in
            UUID(uuidString: entry.itemId).map { ($0, entry.filename) }
        })
    }()

    static let photoItemIDs: Set<UUID> = {
        struct Manifest: Decodable {
            struct Entry: Decodable { var itemId: String }
            var items: [Entry]
        }
        let url = Bundle.main.url(forResource: "photo_items", withExtension: "json", subdirectory: "Resources/Wardrobe")
            ?? Bundle.main.url(forResource: "photo_items", withExtension: "json")
        guard let url, let data = try? Data(contentsOf: url),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data) else { return [] }
        return Set(manifest.items.compactMap { UUID(uuidString: $0.itemId) })
    }()

    func modes(for item: ClothingItem) -> [GarmentDisplayMode] {
        GarmentDisplayMode.allCases.filter { isAvailable($0, for: item) }
    }

    private func isAvailable(_ mode: GarmentDisplayMode, for item: ClothingItem) -> Bool {
        switch mode {
        case .stock:
            return Self.stockFilenames[item.id] != nil
        case .cutout:
            return item.imagePath == nil && bundled(item.imageFilename)
        case .original:
            return item.imagePath != nil || bundled(item.originalFilename)
        case .illustration:
            return GarmentIllustration.isAvailable(for: item)
        }
    }

    private func bundled(_ filename: String?) -> Bool {
        guard let filename, !filename.isEmpty else { return false }
        if let known = availability[filename] { return known }
        let found = BundleImages.url(for: filename) != nil
        availability[filename] = found
        return found
    }
}

extension ClothingItem {
    /// Bundled source photograph, flattened to the app bundle root.
    var originalFilename: String? {
        originalImage.map { ($0 as NSString).lastPathComponent }
    }
}

/// The one place garments are drawn: cutout, original photo, or an approximate illustration.
struct GarmentImageView: View {
    let item: ClothingItem
    var maxPixel: CGFloat = 700
    var compactLabel = false
    /// Only for thumbnails too small to carry a label; the surrounding row must name the piece.
    var showsLabel = true
    var context: GarmentDisplayContext = .browse

    @ObservedObject private var preferences = GarmentDisplayPreferences.shared

    var body: some View {
        let mode = preferences.mode(for: item, context: context)
        ZStack(alignment: .bottomLeading) {
            switch mode {
            case .stock:
                ClothingImage(name: item.name, filename: GarmentDisplayPreferences.stockFilenames[item.id], maxPixel: maxPixel)
            case .cutout:
                ClothingImage(name: item.name, filename: item.imageFilename, maxPixel: maxPixel)
            case .original:
                ClothingImage(name: item.name, filename: item.originalFilename, relativePath: item.imagePath, maxPixel: maxPixel)
            case .illustration:
                ZStack {
                    RotationColor.well
                    GarmentIllustration(item: item)
                        .padding(compactLabel || !showsLabel ? RotationSpace.xs : RotationSpace.md)
                }
                if showsLabel, context == .detail {
                    approximateLabel
                }
            case nil:
                ClothingImage(name: item.name, filename: nil, maxPixel: maxPixel)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(mode == .illustration ? "Approximate illustration of \(item.name)" : item.name)
    }

    private var approximateLabel: some View {
        Text(compactLabel ? "Approx." : "Approximate illustration")
            .font(.caption2)
            .foregroundStyle(RotationColor.secondary)
            .padding(.horizontal, compactLabel ? 4 : 6)
            .padding(.vertical, 2)
            .background(RotationColor.canvas.opacity(0.85))
            .padding(compactLabel ? 3 : RotationSpace.xs)
    }
}

/// Lets the user pick how one piece is shown on its detail page, e.g. an illustration when the photo is damaged.
struct GarmentDisplayPicker: View {
    let item: ClothingItem
    @ObservedObject private var preferences = GarmentDisplayPreferences.shared

    var body: some View {
        let modes = preferences.modes(for: item)
        if modes.count > 1, let current = preferences.mode(for: item) {
            VStack(alignment: .leading, spacing: RotationSpace.xs) {
                Picker("Show as", selection: Binding(
                    get: { current },
                    set: { preferences.set($0, for: item.id) }
                )) {
                    ForEach(modes) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                Text(note(current))
                    .font(.caption)
                    .foregroundStyle(RotationColor.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func note(_ mode: GarmentDisplayMode) -> String {
        switch mode {
        case .stock: "A real product photo. Switch to Cutout or Photo to see your own picture of it."
        case .cutout: "Background removed. If the cutout looks damaged, show the photo or an illustration instead."
        case .original: "The original photograph, unedited."
        case .illustration: "Drawn on this device from the saved color, pattern, and details. Approximate, not a photograph."
        }
    }
}
