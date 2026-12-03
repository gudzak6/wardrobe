import Combine
import SwiftUI

@MainActor
final class ClosetViewModel: ObservableObject {
    @Published var query = ClosetQuery()
    @Published var showsFilters = false

    func filtered(_ items: [ClothingItem]) -> [ClothingItem] {
        query.apply(to: items)
    }
}

struct ClosetView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var closet: ClosetStore
    @EnvironmentObject private var tabs: TabRouter
    @EnvironmentObject private var outfits: OutfitStore
    @Environment(\.horizontalSizeClass) private var sizeClass
    @StateObject private var model = ClosetViewModel()

    var body: some View {
        let items = closet.visible(to: session)
        let filtered = model.filtered(items)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: RotationSpace.lg) {
                    header(count: items.count)
                    sectionSwitch
                    if tabs.closetSection == .saved {
                        SavedOutfitsSection(searchText: model.query.text)
                    } else {
                        pieces(items: items, filtered: filtered)
                    }
                }
                .padding(.horizontal, RotationSpace.lg)
                .padding(.bottom, RotationSpace.xxl)
            }
            .background(RotationColor.canvas)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $model.query.text, prompt: tabs.closetSection == .saved ? "Search saved outfits" : "Search name, brand, or color")
            .toolbar {
                // ToolbarItem(placement: .topBarLeading) {
                //     NavigationLink("Purchases") { PurchasesView() }
                //         .font(.subheadline)
                // }
                if tabs.closetSection == .pieces {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(model.query.activeFilterCount > 0 ? "Filter \(model.query.activeFilterCount)" : "Filter") {
                            model.showsFilters = true
                        }
                        .font(.subheadline.weight(.medium))
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        tabs.showsAdd = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(RotationColor.canvas)
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(RotationColor.ink))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Add to your wardrobe")
                }
            }
            .navigationDestination(for: UUID.self) { id in
                ClothingDetailView(itemID: id)
            }
            .sheet(isPresented: $model.showsFilters) {
                ClosetFilterSheet(query: $model.query, items: items)
            }
        }
        .sheet(isPresented: $tabs.showsAdd) {
            AddClothingView()
        }
    }

    @ViewBuilder
    private func pieces(items: [ClothingItem], filtered: [ClothingItem]) -> some View {
        categoryRow
        if items.isEmpty {
            GettingStartedTasks { tabs.openAdd() }
        } else if filtered.isEmpty {
            EmptyState(title: emptyTitle, message: emptyMessage(hasItems: true))
        } else {
            LazyVGrid(columns: columns, spacing: RotationSpace.lg) {
                ForEach(filtered) { item in
                    NavigationLink(value: item.id) {
                        ClothingTile(item: item)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var sectionSwitch: some View {
        let savedCount = outfits.visible(to: session, closet: closet.items).count
        return HStack(spacing: RotationSpace.lg) {
            sectionButton(.pieces, title: "Pieces")
            sectionButton(.saved, title: savedCount > 0 ? "Saved outfits · \(savedCount)" : "Saved outfits")
            Spacer(minLength: 0)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(RotationColor.hairline).frame(height: 1)
        }
    }

    private func sectionButton(_ section: ClosetSection, title: String) -> some View {
        let selected = tabs.closetSection == section
        return Button {
            tabs.closetSection = section
        } label: {
            Text(title)
                .font(.subheadline.weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? RotationColor.ink : RotationColor.secondary)
                .frame(minHeight: 44)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(selected ? RotationColor.ink : .clear)
                        .frame(height: 2)
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var columns: [GridItem] {
        let count = sizeClass == .regular ? 3 : 2
        return Array(repeating: GridItem(.flexible(), spacing: RotationSpace.md), count: count)
    }

    private func header(count: Int) -> some View {
        VStack(alignment: .leading, spacing: RotationSpace.xs) {
            Text("Closet")
                .font(RotationFont.display)
                .foregroundStyle(RotationColor.ink)
            Text(count == 1 ? "1 piece" : "\(count) pieces")
                .font(.subheadline)
                .foregroundStyle(RotationColor.secondary)
            if session.mode == .demo {
                MetaLabel(text: "Demo wardrobe")
            }
        }
        .padding(.top, RotationSpace.sm)
    }

    private var categoryRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: RotationSpace.sm) {
                categoryButton(nil, title: "All")
                ForEach(ClothingCategory.allCases) { category in
                    categoryButton(category, title: category.title)
                }
            }
        }
    }

    private func categoryButton(_ category: ClothingCategory?, title: String) -> some View {
        let selected = model.query.category == category
        return Button(title) {
            model.query.category = category
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(selected ? RotationColor.canvas : RotationColor.ink)
        .padding(.horizontal, RotationSpace.sm)
        .frame(minHeight: 44)
        .background(selected ? RotationColor.ink : Color.clear)
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var emptyTitle: String {
        if !model.query.text.isEmpty { return "Nothing matches" }
        if model.query.category == .shoes { return "No shoes yet" }
        if model.query.activeFilterCount > 0 { return "Nothing in this filter" }
        return "The closet is empty"
    }

    private func emptyMessage(hasItems: Bool) -> String {
        if model.query.category == .shoes {
            return "Add shoes when you have them. Rotation will not invent a pair to finish an outfit."
        }
        if !hasItems {
            return "Add a piece you own. Rotation will not invent clothes to fill the closet."
        }
        return "Try a different category, color, or search."
    }
}
