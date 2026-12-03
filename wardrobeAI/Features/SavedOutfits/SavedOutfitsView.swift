import SwiftUI

struct SavedOutfitsView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RotationSpace.lg) {
                Text("Saved")
                    .font(RotationFont.display)
                    .foregroundStyle(RotationColor.ink)
                SavedOutfitsSection()
            }
            .padding(RotationSpace.lg)
        }
        .background(RotationColor.canvas)
        .navigationTitle("Saved")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Filters and grid of saved outfits, for use inside a scrolling screen.
struct SavedOutfitsSection: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var closet: ClosetStore
    @EnvironmentObject private var outfits: OutfitStore
    var searchText = ""
    @State private var occasion: Occasion?
    @State private var style: String?

    var body: some View {
        let saved = filtered(outfits.visible(to: session, closet: closet.items))
        VStack(alignment: .leading, spacing: RotationSpace.lg) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: RotationSpace.sm) {
                    filterChip("All", selected: occasion == nil) { occasion = nil }
                    ForEach(Occasion.allCases) { value in
                        filterChip(value.title, selected: occasion == value) { occasion = value }
                    }
                }
            }
            if !styles.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: RotationSpace.sm) {
                        filterChip("Any style", selected: style == nil) { style = nil }
                        ForEach(styles, id: \.self) { value in
                            filterChip(value, selected: style == value) { style = value }
                        }
                    }
                }
            }
            if saved.isEmpty {
                EmptyState(
                    title: searchText.isEmpty ? "No saved outfits" : "Nothing matches",
                    message: searchText.isEmpty
                        ? "Save a recommendation from Today or AI Stylist. Sample outfits stay available there until you save them."
                        : "Try a different outfit name, occasion, or style."
                )
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: RotationSpace.md), GridItem(.flexible(), spacing: RotationSpace.md)], spacing: RotationSpace.lg) {
                    ForEach(saved) { outfit in
                        NavigationLink {
                            SavedOutfitDetailView(outfitID: outfit.id)
                        } label: {
                            savedTile(outfit)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var styles: [String] {
        Array(Set(outfits.outfits.map(\.style))).sorted()
    }

    private func filtered(_ source: [Outfit]) -> [Outfit] {
        let text = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return source.filter { outfit in
            if let occasion, outfit.occasion != occasion { return false }
            if let style, outfit.style != style { return false }
            if !text.isEmpty,
               ![outfit.name, outfit.style, outfit.occasion.title].contains(where: { $0.localizedCaseInsensitiveContains(text) }) {
                return false
            }
            return true
        }
    }

    private func savedTile(_ outfit: Outfit) -> some View {
        let items = closet.items
        return VStack(alignment: .leading, spacing: RotationSpace.xs) {
            if let visual = OutfitAssembly.visuals(for: outfit, in: items).first,
               case .present(_, let item) = visual {
                GarmentImageView(item: item, maxPixel: 500, compactLabel: true)
                    .aspectRatio(RotationImageRatio.clothing, contentMode: .fit)
            }
            Text(outfit.name)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(RotationColor.ink)
                .lineLimit(2)
            Text(outfit.occasion.title + (outfit.isFavorite ? " · Favorite" : ""))
                .font(.caption)
                .foregroundStyle(RotationColor.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func filterChip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.subheadline)
            .foregroundStyle(selected ? RotationColor.canvas : RotationColor.ink)
            .padding(.horizontal, RotationSpace.sm)
            .frame(minHeight: 44)
            .background(selected ? RotationColor.ink : Color.clear)
            .buttonStyle(.plain)
    }
}

struct SavedOutfitDetailView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var closet: ClosetStore
    @EnvironmentObject private var outfits: OutfitStore
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var studio: OutfitStudioModel
    @EnvironmentObject private var tabs: TabRouter
    @Environment(\.dismiss) private var dismiss

    let outfitID: UUID
    @State private var confirmDelete = false
    @State private var feedback = 0

    private var outfit: Outfit? { outfits.outfits.first { $0.id == outfitID } }

    var body: some View {
        Group {
            if let outfit {
                content(outfit)
            } else {
                EmptyState(title: "Outfit removed", message: "This saved outfit is no longer available.")
                    .padding(RotationSpace.lg)
            }
        }
        .background(RotationColor.canvas)
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Delete this outfit?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                let id = outfitID
                let remote = session.mode == .local
                try? outfits.delete(id: id)
                if remote {
                    Task { await ClosetSync.removeOutfit(id: id) }
                }
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        }
        .sensoryFeedback(.success, trigger: feedback)
    }

    private func content(_ outfit: Outfit) -> some View {
        let worn = outfits.wearCount(for: outfit.id)
        let draft = OutfitDraft(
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
        )
        return ScrollView {
            VStack(alignment: .leading, spacing: RotationSpace.lg) {
                OutfitCollage(visuals: OutfitAssembly.visuals(for: outfit, in: closet.items))
                Text(outfit.name)
                    .font(RotationFont.title)
                    .foregroundStyle(RotationColor.ink)
                Text("\(outfit.occasion.title) · \(outfit.style)")
                    .font(.subheadline)
                    .foregroundStyle(RotationColor.secondary)
                Text(outfit.explanation)
                    .font(RotationFont.body)
                    .foregroundStyle(RotationColor.ink)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                if let layering = outfit.layering, !layering.isEmpty {
                    Text(layering).font(.subheadline).foregroundStyle(RotationColor.secondary)
                }
                Text(worn == 1 ? "Worn once" : "Worn \(worn) times")
                    .font(.subheadline)
                    .foregroundStyle(RotationColor.secondary)
                Button(outfit.isFavorite ? "Favorited" : "Favorite") {
                    try? outfits.toggleFavorite(id: outfit.id)
                    feedback += 1
                }
                .buttonStyle(RotationPrimaryButton())
                Button(outfits.wornToday(draft) ? "Worn today" : "Mark as worn") {
                    try? environment.markWorn(draft)
                    feedback += 1
                }
                .buttonStyle(RotationQuietButton())
                .disabled(outfits.wornToday(draft))
                Button("Edit in outfit builder") {
                    studio.load(outfit)
                    studio.showsEditor = true
                    tabs.tab = .studio
                }
                .buttonStyle(RotationQuietButton())
                Button("Duplicate") {
                    try? outfits.duplicate(id: outfit.id)
                    feedback += 1
                }
                .buttonStyle(RotationQuietButton())
                Button("Delete", role: .destructive) { confirmDelete = true }
                    .frame(minHeight: 44)
            }
            .padding(RotationSpace.lg)
        }
    }
}
