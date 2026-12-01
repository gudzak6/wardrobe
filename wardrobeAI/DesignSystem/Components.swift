import SwiftUI

private struct ImageStoreKey: EnvironmentKey {
    static let defaultValue: ImageStore? = nil
}

extension EnvironmentValues {
    var imageStore: ImageStore? {
        get { self[ImageStoreKey.self] }
        set { self[ImageStoreKey.self] = newValue }
    }
}

struct ClothingImage: View {
    var name: String
    var filename: String?
    var relativePath: String?
    var maxPixel: CGFloat = 700

    @Environment(\.imageStore) private var imageStore
    @State private var uiImage: UIImage?

    var body: some View {
        ZStack {
            RotationColor.well
            if let uiImage {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFit()
                    .padding(RotationSpace.xs)
            } else {
                Text(monogram)
                    .font(RotationFont.headline)
                    .foregroundStyle(RotationColor.tertiary)
            }
        }
        .task(id: "\(filename ?? "")|\(relativePath ?? "")|\(Int(maxPixel))") {
            let loaded = ClothingThumbnails.image(
                filename: filename,
                relativePath: relativePath,
                imageStore: imageStore,
                maxPixel: maxPixel
            )
            withAnimation(.easeOut(duration: 0.3)) {
                uiImage = loaded
            }
        }
    }

    private var monogram: String {
        let letter = name.trimmingCharacters(in: .whitespacesAndNewlines).first
        return letter.map { String($0).uppercased() } ?? "·"
    }
}

struct ClothingTile: View {
    let item: ClothingItem

    var body: some View {
        VStack(alignment: .leading, spacing: RotationSpace.xs) {
            GarmentImageView(item: item, maxPixel: 500, compactLabel: true)
                .aspectRatio(RotationImageRatio.clothing, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: RotationRadius.hairline, style: .continuous))
            Text(item.name)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(RotationColor.ink)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Text(item.detailLine)
                .font(RotationFont.meta)
                .foregroundStyle(RotationColor.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.name), \(item.detailLine)")
        .accessibilityAddTraits(.isButton)
    }
}

struct MetaLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(RotationFont.meta)
            .tracking(1.1)
            .textCase(.uppercase)
            .foregroundStyle(RotationColor.secondary)
    }
}

struct SectionHeading: View {
    let title: String

    var body: some View {
        Text(title)
            .font(RotationFont.section)
            .foregroundStyle(RotationColor.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct RotationPrimaryButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .foregroundStyle(RotationColor.canvas)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(RotationColor.ink.opacity(configuration.isPressed ? 0.82 : 1))
    }
}

struct RotationQuietButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .foregroundStyle(RotationColor.ink.opacity(configuration.isPressed ? 0.55 : 1))
            .frame(maxWidth: .infinity, minHeight: 48)
    }
}

/// A tappable field that opens a chooser: outlined, with a chevron so it reads as a control.
struct RotationSelectorButton: View {
    let title: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: RotationSpace.sm) {
                Text(title)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.down")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(RotationColor.secondary)
            }
            .font(.body.weight(.medium))
            .padding(.horizontal, RotationSpace.md)
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(RotationSelectorStyle())
    }
}

private struct RotationSelectorStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(RotationColor.ink)
            .background(configuration.isPressed ? RotationColor.well : RotationColor.canvas)
            .overlay(
                RoundedRectangle(cornerRadius: RotationRadius.small, style: .continuous)
                    .stroke(RotationColor.ink.opacity(0.35), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: RotationRadius.small, style: .continuous))
    }
}

struct ChoiceChips: View {
    let titles: [String]
    let selection: Set<String>
    var onToggle: (String) -> Void

    var body: some View {
        FlowChoice(titles: titles, selection: selection, onToggle: onToggle)
    }
}

private struct FlowChoice: View {
    let titles: [String]
    let selection: Set<String>
    var onToggle: (String) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 108), spacing: RotationSpace.xs)], alignment: .leading, spacing: RotationSpace.xs) {
            ForEach(titles, id: \.self) { title in
                let selected = selection.contains(title)
                Button(title) { onToggle(title) }
                    .font(.subheadline)
                    .foregroundStyle(selected ? RotationColor.canvas : RotationColor.ink)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .padding(.horizontal, RotationSpace.xs)
                    .background(selected ? RotationColor.ink : Color.clear)
                    .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

struct EmptyState: View {
    let title: String
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: RotationSpace.sm) {
            Text(title)
                .font(RotationFont.headline)
                .foregroundStyle(RotationColor.ink)
            Text(message)
                .font(RotationFont.body)
                .foregroundStyle(RotationColor.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, RotationSpace.lg)
    }
}

struct OutfitCollage: View {
    let visuals: [PieceVisual]
    var isEditing = false
    var onSelect: (ClothingItem) -> Void = { _ in }
    var onLock: (UUID) -> Void = { _ in }
    var onReplace: (OutfitPieceRef) -> Void = { _ in }
    var onRemove: (UUID) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: RotationSpace.lg) {
            ForEach(visuals) { visual in
                VStack(alignment: .leading, spacing: RotationSpace.xs) {
                    MetaLabel(text: visual.piece.role.title)
                    switch visual {
                    case .present(_, let item):
                        Button {
                            onSelect(item)
                        } label: {
                            GarmentImageView(item: item, maxPixel: 1000)
                            .aspectRatio(RotationImageRatio.editorial, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: RotationRadius.hairline, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(visual.piece.role.title), \(item.name)")
                    case .missing(let piece):
                        VStack(alignment: .leading, spacing: RotationSpace.xs) {
                            Text(piece.itemName.isEmpty ? "This piece is no longer in the closet." : piece.itemName)
                                .font(RotationFont.body)
                                .foregroundStyle(RotationColor.ink)
                            Text("The photograph is no longer available.")
                                .font(.subheadline)
                                .foregroundStyle(RotationColor.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 160, alignment: .leading)
                        .padding(RotationSpace.md)
                        .background(RotationColor.well)
                    }
                    if isEditing {
                        editControls(visual)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func editControls(_ visual: PieceVisual) -> some View {
        let piece = visual.piece
        HStack(spacing: RotationSpace.md) {
            Button(piece.isLocked ? "Unlock" : "Lock") { onLock(piece.itemID) }
            Button("Replace") { onReplace(piece) }
            if piece.role == .outerwear || piece.role == .accessory {
                Button("Remove") { onRemove(piece.id) }
            }
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(RotationColor.ink)
        .frame(minHeight: 44)
        .buttonStyle(.plain)
    }
}

enum OutfitAssembly {
    static func visuals(for draft: OutfitDraft, in items: [ClothingItem]) -> [PieceVisual] {
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        return draft.pieces.sorted { $0.order < $1.order }.map { piece in
            if let item = byID[piece.itemID] {
                return .present(piece, item)
            }
            return .missing(piece)
        }
    }

    static func visuals(for outfit: Outfit, in items: [ClothingItem]) -> [PieceVisual] {
        visuals(for: OutfitDraft(
            id: outfit.id,
            name: outfit.name,
            occasion: outfit.occasion,
            style: outfit.style,
            explanation: outfit.explanation,
            layering: outfit.layering,
            adjustments: outfit.adjustments,
            pieces: outfit.pieces,
            missingCategories: [],
            isCurated: false
        ), in: items)
    }
}
