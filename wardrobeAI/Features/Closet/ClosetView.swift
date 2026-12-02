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
    @Environment(\.horizontalSizeClass) private var sizeClass
    @StateObject private var model = ClosetViewModel()

    var body: some View {
        let items = closet.visible(to: session)
        let filtered = model.filtered(items)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: RotationSpace.lg) {
                    header(count: items.count)
                    categoryRow
                    if items.isEmpty {
                        GettingStartedTasks { tabs.tab = .add }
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
                .padding(.horizontal, RotationSpace.lg)
                .padding(.bottom, RotationSpace.xxl)
            }
            .background(RotationColor.canvas)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $model.query.text, prompt: "Search name, brand, or color")
            .toolbar {
                // ToolbarItem(placement: .topBarLeading) {
                //     NavigationLink("Purchases") { PurchasesView() }
                //         .font(.subheadline)
                // }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(model.query.activeFilterCount > 0 ? "Filter \(model.query.activeFilterCount)" : "Filter") {
                        model.showsFilters = true
                    }
                    .font(.subheadline.weight(.medium))
                }
            }
            .navigationDestination(for: UUID.self) { id in
                ClothingDetailView(itemID: id)
            }
            .sheet(isPresented: $model.showsFilters) {
                ClosetFilterSheet(query: $model.query, items: items)
            }
        }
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
