import PhotosUI
import SwiftUI

struct ClothingDetailView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var closet: ClosetStore
    @EnvironmentObject private var outfits: OutfitStore
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var tabs: TabRouter
    @EnvironmentObject private var studio: OutfitStudioModel
    @Environment(\.dismiss) private var dismiss

    let itemID: UUID
    @State private var isEditing = false
    @State private var showReplace = false
    @State private var showProductReplace = false
    @State private var replaceItem: PhotosPickerItem?
    @State private var confirmDelete = false
    @State private var feedback = 0
    @State private var showsDetails = false

    private var item: ClothingItem? { closet.item(id: itemID) }

    var body: some View {
        Group {
            if let item {
                detail(item)
            } else {
                EmptyState(title: "This piece is gone", message: "It is no longer in the closet.")
                    .padding(RotationSpace.lg)
            }
        }
        .background(RotationColor.canvas)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $isEditing) {
            if let item {
                NavigationStack {
                    ClothingEditor(item: item, image: nil) { updated in
                        try? environment.saveClothing(updated, image: nil)
                        isEditing = false
                    } onCancel: {
                        isEditing = false
                    }
                }
            }
        }
        .photosPicker(isPresented: $showReplace, selection: $replaceItem, matching: .images)
        .sheet(isPresented: $showProductReplace) {
            NavigationStack {
                ReplaceProductImageView(itemID: itemID) {
                    showProductReplace = false
                    feedback += 1
                } onCancel: {
                    showProductReplace = false
                }
            }
        }
        .onChange(of: replaceItem) { _, selection in
            guard let selection else { return }
            Task {
                if let data = try? await selection.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    try? environment.replaceImage(id: itemID, image: image)
                    feedback += 1
                }
                replaceItem = nil
            }
        }
        .confirmationDialog("Delete this piece?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                try? environment.deleteClothing(id: itemID)
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saved outfits keep their record. This photograph will leave the closet.")
        }
        .sensoryFeedback(.success, trigger: feedback)
    }

    private func detail(_ item: ClothingItem) -> some View {
        let related = outfits.containing(itemID: item.id, session: session, closet: closet.items)
        return ScrollView {
            VStack(alignment: .leading, spacing: RotationSpace.lg) {
                GarmentImageView(item: item, maxPixel: 1400, context: .detail)
                    .aspectRatio(RotationImageRatio.editorial, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: RotationRadius.hairline, style: .continuous))
                GarmentDisplayPicker(item: item)
                VStack(alignment: .leading, spacing: RotationSpace.xs) {
                    Text(item.name)
                        .font(RotationFont.title)
                        .foregroundStyle(RotationColor.ink)
                    if let brand = item.brand, !brand.isEmpty {
                        Text(brand)
                            .font(.subheadline)
                            .foregroundStyle(RotationColor.secondary)
                    }
                }
                details(item)
                if item.purchasePrice != nil || item.purchaseDate != nil || item.productURL != nil {
                    purchase(item)
                }
                Text(item.wearCount == 1 ? "Worn once" : "Worn \(item.wearCount) times")
                    .font(.subheadline)
                    .foregroundStyle(RotationColor.secondary)
                if let description = item.visualDescription, !description.isEmpty {
                    Text(description)
                        .font(RotationFont.body)
                        .foregroundStyle(RotationColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !related.isEmpty {
                    SectionHeading(title: "Saved outfits")
                    ForEach(related) { outfit in
                        NavigationLink(value: SavedOutfitLink(id: outfit.id)) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(outfit.name)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(RotationColor.ink)
                                Text(outfit.occasion.title)
                                    .font(.caption)
                                    .foregroundStyle(RotationColor.secondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }
                    }
                }
                Button("Style this piece") {
                    studio.focus(on: item.id)
                    studio.showsEditor = false
                    environment.personalStylist.begin(anchor: item.id)
                    tabs.showsAIStylist = true
                    tabs.tab = .studio
                }
                .buttonStyle(RotationPrimaryButton())
            }
            .padding(RotationSpace.lg)
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("More") {
                    Button("Edit") { isEditing = true }
                    Button("Replace product image") { showProductReplace = true }
                    Button("Replace image") { showReplace = true }
                    Button(item.status == .archived ? "Archived" : "Archive") {
                        try? environment.archive(id: item.id)
                        feedback += 1
                        dismiss()
                    }
                    .disabled(item.status == .archived)
                    Button("Delete", role: .destructive) { confirmDelete = true }
                }
            }
        }
        .navigationDestination(for: SavedOutfitLink.self) { link in
            SavedOutfitDetailView(outfitID: link.id)
        }
    }

    private func details(_ item: ClothingItem) -> some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.2)) { showsDetails.toggle() }
            } label: {
                HStack {
                    Text("Details")
                        .font(.body.weight(.medium))
                        .foregroundStyle(RotationColor.ink)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(RotationColor.secondary)
                        .rotationEffect(.degrees(showsDetails ? 180 : 0))
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Details")
            .accessibilityValue(showsDetails ? "Expanded" : "Collapsed")
            .accessibilityHint(showsDetails ? "Hides this piece's attributes" : "Shows this piece's attributes")
            Rectangle()
                .fill(RotationColor.hairline)
                .frame(height: 1)
            if showsDetails {
                facts(item)
                    .transition(.opacity)
            }
        }
    }

    private func facts(_ item: ClothingItem) -> some View {
        VStack(spacing: 0) {
            fact("Category", item.category.title)
            fact("Type", item.subcategory.title)
            if let size = item.size, !size.isEmpty { fact("Size", size) }
            fact("Color", item.primaryColor ?? "—")
            if let family = item.colorFamily, !family.isEmpty { fact("Color family", family) }
            if let hex = item.colorHex, !hex.isEmpty { fact("Hex", hex) }
            if !item.secondaryColors.isEmpty {
                fact("Also", item.secondaryColors.joined(separator: ", "))
            }
            fact("Pattern", item.pattern?.capitalized ?? "—")
            if let texture = item.texture, !texture.isEmpty { fact("Texture", texture) }
            fact("Material", item.material ?? "—")
            if let sleeve = item.sleeveLength, !sleeve.isEmpty { fact("Sleeve", sleeve) }
            if let collar = item.collarType, !collar.isEmpty { fact("Collar", collar) }
            if let neckline = item.neckline, !neckline.isEmpty { fact("Neckline", neckline) }
            if let silhouette = item.silhouette, !silhouette.isEmpty { fact("Silhouette", silhouette) }
            if let branding = item.visibleBranding, !branding.isEmpty { fact("Branding", branding) }
            fact("Fit", item.fit ?? "—")
            fact("Style", item.styleTags.isEmpty ? "—" : item.styleTags.joined(separator: ", "))
            fact("Formality", item.formality?.title ?? "—")
            fact("Season", item.seasons.isEmpty ? "—" : item.seasons.map(\.title).joined(separator: ", "))
            fact("Warmth", item.warmth?.title ?? "—")
            if let layer = item.layeringRole, !layer.isEmpty { fact("Layering", layer) }
            if !item.occasions.isEmpty { fact("Occasions", item.occasions.joined(separator: ", ")) }
            if !item.compatibleColors.isEmpty { fact("Works with", item.compatibleColors.joined(separator: ", ")) }
            if let confidence = item.analysisConfidence {
                fact("Confidence", confidence.formatted(.number.precision(.fractionLength(2))))
            }
            if item.needsReview, !item.reviewReasons.isEmpty {
                fact("Review", item.reviewReasons.joined(separator: " "))
            }
        }
    }

    private func fact(_ label: String, _ value: String) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(label)
                    .foregroundStyle(RotationColor.secondary)
                Spacer(minLength: RotationSpace.md)
                Text(value)
                    .foregroundStyle(RotationColor.ink)
                    .multilineTextAlignment(.trailing)
            }
            .font(.subheadline)
            .padding(.vertical, RotationSpace.sm)
            Rectangle()
                .fill(RotationColor.hairline)
                .frame(height: 1)
        }
        .accessibilityElement(children: .combine)
    }

    private func purchase(_ item: ClothingItem) -> some View {
        VStack(alignment: .leading, spacing: RotationSpace.xs) {
            SectionHeading(title: "Purchase")
            if let price = item.purchasePrice {
                Text(price.formatted(.currency(code: Locale.current.currency?.identifier ?? "USD")))
                    .foregroundStyle(RotationColor.ink)
            }
            if let date = item.purchaseDate {
                Text(date.formatted(date: .abbreviated, time: .omitted))
                    .foregroundStyle(RotationColor.secondary)
            }
            if let raw = item.productURL, let url = URL(string: raw), url.scheme == "https" || url.scheme == "http" {
                Link(url.host() ?? "Product page", destination: url)
            }
        }
        .font(.subheadline)
    }
}

struct SavedOutfitLink: Hashable {
    let id: UUID
}
