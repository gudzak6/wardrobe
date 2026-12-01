import SwiftUI

/// Side-by-side review of each clothing photograph and its drawn illustration.
struct GarmentIllustrationPreview: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var closet: ClosetStore

    var body: some View {
        let items = closet.visible(to: session)
        let groups = GarmentKind.allCases.compactMap { kind -> (GarmentKind, [ClothingItem])? in
            guard kind.templateName != nil else { return nil }
            let matches = items.filter { GarmentKind.classify($0) == kind }.sorted { $0.name < $1.name }
            return matches.isEmpty ? nil : (kind, matches)
        }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: RotationSpace.lg, pinnedViews: []) {
                Text("Illustrations are approximate. They are drawn on this device from each piece's recorded color, pattern, collar, sleeve, fit, and texture. They stand in for every piece across the app; open a piece to see its photo.")
                    .font(.subheadline)
                    .foregroundStyle(RotationColor.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(groups, id: \.0) { kind, matches in
                    SectionHeading(title: "\(kind.title) · \(matches.count)")
                    ForEach(matches) { item in
                        row(item)
                    }
                }
            }
            .padding(RotationSpace.lg)
        }
        .background(RotationColor.canvas)
        .navigationTitle("Clothing illustrations")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ item: ClothingItem) -> some View {
        VStack(alignment: .leading, spacing: RotationSpace.xs) {
            HStack(spacing: RotationSpace.xs) {
                GarmentImageView(item: item, maxPixel: 500, showsLabel: false)
                    .aspectRatio(0.8, contentMode: .fit)
                GarmentIllustration(item: item)
                    .padding(RotationSpace.xs)
                    .frame(maxWidth: .infinity)
                    .aspectRatio(0.8, contentMode: .fit)
                    .background(RotationColor.well)
            }
            .clipShape(RoundedRectangle(cornerRadius: RotationRadius.small, style: .continuous))
            Text(item.name)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(RotationColor.ink)
            Text(attributes(item))
                .font(.caption)
                .foregroundStyle(RotationColor.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func attributes(_ item: ClothingItem) -> String {
        [
            item.colorHex,
            item.secondaryColors.isEmpty ? nil : "with " + item.secondaryColors.joined(separator: ", "),
            item.pattern,
            item.collarType,
            item.sleeveLength,
            item.fit,
            item.texture,
        ]
        .compactMap { $0 }
        .joined(separator: " · ")
    }
}
