import SwiftUI

/// The AI Stylist tab: choose between AI styling and building an outfit by hand.
struct PersonalStylistView: View {
    @EnvironmentObject private var studio: OutfitStudioModel
    @EnvironmentObject private var stylist: PersonalStylistStore
    @EnvironmentObject private var tabs: TabRouter

    var body: some View {
        let items = stylist.items
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: RotationSpace.lg) {
                    VStack(alignment: .leading, spacing: RotationSpace.xs) {
                        Text("AI Stylist")
                            .font(RotationFont.display.weight(.semibold))
                            .foregroundStyle(RotationColor.ink)
                        Text("Create outfits with AI or build one yourself.")
                            .font(RotationFont.body)
                            .foregroundStyle(RotationColor.secondary)
                    }
                    .padding(.top, RotationSpace.sm)
                    if items.isEmpty {
                        GettingStartedTasks { tabs.openAdd() }
                    } else {
                        HStack(alignment: .top, spacing: RotationSpace.sm) {
                            Button {
                                tabs.showsAIStylist = true
                            } label: {
                                AIStyleCard(art: StylistCardArt(items: items))
                            }
                            .buttonStyle(StylistCardStyle())
                            .accessibilityLabel("Let AI style an outfit")
                            .accessibilityHint("Get a complete look based on a piece, occasion, and your style")
                            Button {
                                studio.showsEditor = true
                            } label: {
                                ManualBuildCard(art: StylistCardArt(items: items))
                            }
                            .buttonStyle(StylistCardStyle())
                            .accessibilityLabel("Build an outfit manually")
                            .accessibilityHint("Pick pieces from your closet and save the outfit")
                        }
                    }
                }
                .padding(.horizontal, RotationSpace.lg)
                .padding(.bottom, RotationSpace.xl)
            }
            .background(RotationColor.canvas)
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $tabs.showsAIStylist) { AIStylistFlowView() }
            .navigationDestination(isPresented: $studio.showsEditor) { OutfitEditorView() }
        }
        .onAppear { stylist.prepare() }
    }
}

// MARK: - Landing cards

/// The garments drawn on the landing cards: the user's own pieces when the closet has them.
private struct StylistCardArt {
    let top: ClothingItem
    let bottom: ClothingItem
    let shoes: ClothingItem

    init(items: [ClothingItem]) {
        func pick(_ category: ClothingCategory, _ fallback: ClothingItem) -> ClothingItem {
            items.first { $0.category == category && GarmentIllustration.isAvailable(for: $0) } ?? fallback
        }
        top = pick(.tops, IntroGarments.sweater)
        bottom = pick(.bottoms, IntroGarments.trousers)
        shoes = pick(.shoes, IntroGarments.sneakers)
    }
}

private struct StylistCardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

private struct StylistCardText: View {
    let icon: String
    let title: String
    let message: String
    let color: Color
    let secondary: Color

    var body: some View {
        VStack(alignment: .leading, spacing: RotationSpace.xs) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(color)
                .padding(.bottom, RotationSpace.xxs)
            Text(title)
                .font(RotationFont.headline.weight(.semibold))
                .foregroundStyle(color)
                .minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true)
            Text(message)
                .font(.footnote)
                .foregroundStyle(secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct CardArrow: View {
    let foreground: Color
    let background: Color

    var body: some View {
        Image(systemName: "arrow.right")
            .font(.body.weight(.semibold))
            .foregroundStyle(foreground)
            .frame(width: 44, height: 44)
            .background(Circle().fill(background))
    }
}

private struct AIStyleCard: View {
    let art: StylistCardArt

    var body: some View {
        VStack(alignment: .leading, spacing: RotationSpace.md) {
            StylistCardText(
                icon: "sparkles",
                title: "Let AI style an outfit",
                message: "Get a complete look based on a piece, occasion and your style.",
                color: RotationColor.canvas,
                secondary: RotationColor.canvas.opacity(0.8)
            )
            Spacer(minLength: 0)
            ZStack(alignment: .bottomTrailing) {
                ZStack {
                    GarmentIllustration(item: art.top)
                        .frame(width: 104)
                        .offset(x: -24, y: -14)
                    GarmentIllustration(item: art.bottom)
                        .frame(width: 96)
                        .offset(x: 30, y: -6)
                    GarmentIllustration(item: art.shoes)
                        .frame(width: 76)
                        .offset(x: -16, y: 48)
                }
                .frame(maxWidth: .infinity, minHeight: 170)
                CardArrow(foreground: RotationColor.ink, background: RotationColor.canvas)
            }
        }
        .padding(RotationSpace.md)
        .frame(maxWidth: .infinity, minHeight: 420, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(RotationColor.ink))
    }
}

private struct ManualBuildCard: View {
    let art: StylistCardArt

    var body: some View {
        VStack(alignment: .leading, spacing: RotationSpace.md) {
            StylistCardText(
                icon: "square.stack.3d.up",
                title: "Build an outfit manually",
                message: "Pick pieces from your closet, put them together and save your favorite outfits.",
                color: RotationColor.ink,
                secondary: RotationColor.secondary
            )
            Spacer(minLength: 0)
            ZStack(alignment: .bottomTrailing) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    tile { GarmentIllustration(item: art.top) }
                    tile { GarmentIllustration(item: art.bottom) }
                    tile { GarmentIllustration(item: art.shoes) }
                    tile {
                        Image(systemName: "plus")
                            .font(.title3)
                            .foregroundStyle(RotationColor.tertiary)
                    }
                }
                .padding(.trailing, 28)
                .padding(.bottom, 8)
                CardArrow(foreground: RotationColor.canvas, background: RotationColor.ink)
            }
        }
        .padding(RotationSpace.md)
        .frame(maxWidth: .infinity, minHeight: 420, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(RotationColor.well))
    }

    private func tile<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(6)
            .frame(maxWidth: .infinity)
            .aspectRatio(1, contentMode: .fit)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(RotationColor.canvas.opacity(0.7)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(RotationColor.hairline, lineWidth: 1))
    }
}

// MARK: - AI flow

/// Pick one piece, and the stylist builds three looks around it from this closet.
struct AIStylistFlowView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var closet: ClosetStore
    @EnvironmentObject private var outfits: OutfitStore
    @EnvironmentObject private var studio: OutfitStudioModel
    @EnvironmentObject private var stylist: PersonalStylistStore
    @EnvironmentObject private var tabs: TabRouter
    @State private var showsPicker = false
    @State private var refiningLook: AnchorLook?
    @State private var showsBuilder = false
    @State private var feedback = 0
    @FocusState private var noteFocused: Bool

    var body: some View {
        let items = stylist.items
        ScrollView {
            VStack(alignment: .leading, spacing: RotationSpace.lg) {
                header
                if items.isEmpty {
                    GettingStartedTasks { tabs.openAdd() }
                } else if stylist.readiness.canDress {
                    anchorCard
                    preferences
                    noteField
                    styleButton
                    results(items)
                } else {
                    VStack(alignment: .leading, spacing: RotationSpace.md) {
                        EmptyState(title: "Not enough to style yet", message: stylist.readiness.guidance)
                        Button("Add a piece") { tabs.openAdd() }
                            .buttonStyle(RotationPrimaryButton())
                    }
                }
            }
            .padding(RotationSpace.lg)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(RotationColor.canvas)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showsBuilder) { OutfitEditorView() }
        .navigationDestination(for: UUID.self) { id in ClothingDetailView(itemID: id) }
        .sheet(isPresented: $showsPicker) {
            AnchorPickerSheet(items: items, selection: stylist.anchorID) { id in
                stylist.select(anchor: id)
            }
        }
        .sheet(item: $refiningLook) { look in
            AnchorRefineSheet(look: look, anchorID: stylist.result?.anchorID, items: items) { action in
                Task { await stylist.refine(lookID: look.id, action: action) }
            } onOpenBuilder: {
                studio.load(draft: look.draft, occasion: look.occasion)
                showsBuilder = true
            }
        }
        .onAppear { stylist.prepare() }
        .onChange(of: closet.items) { _, _ in stylist.reconcileWardrobe() }
        .sensoryFeedback(.success, trigger: feedback)
    }

    // MARK: Inputs

    private var header: some View {
        VStack(alignment: .leading, spacing: RotationSpace.xs) {
            Text("Style an outfit")
                .font(RotationFont.title)
                .foregroundStyle(RotationColor.ink)
            Text("Great outfits start with what you already own.")
                .font(.subheadline)
                .foregroundStyle(RotationColor.secondary)
        }
    }

    @ViewBuilder
    private var anchorCard: some View {
        if let anchor = stylist.anchor {
            VStack(alignment: .leading, spacing: RotationSpace.sm) {
                MetaLabel(text: "Your selected piece")
                HStack(alignment: .center, spacing: RotationSpace.md) {
                    NavigationLink(value: anchor.id) {
                        GarmentImageView(item: anchor, maxPixel: 300, compactLabel: true)
                            .frame(width: 76, height: 100)
                            .clipShape(RoundedRectangle(cornerRadius: RotationRadius.small, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open \(anchor.name)")
                    VStack(alignment: .leading, spacing: 3) {
                        Text(anchor.name)
                            .font(.body.weight(.medium))
                            .foregroundStyle(RotationColor.ink)
                            .lineLimit(2)
                        if let brand = anchor.brand, !brand.isEmpty {
                            Text(brand)
                                .font(.subheadline)
                                .foregroundStyle(RotationColor.secondary)
                                .lineLimit(1)
                        }
                        Text([anchor.category.title, anchor.primaryColor?.capitalized].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(RotationColor.tertiary)
                            .lineLimit(1)
                        Button("Change item") { showsPicker = true }
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(RotationColor.ink)
                            .underline()
                            .frame(minHeight: 32)
                            .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(RotationSpace.sm)
                .overlay(RoundedRectangle(cornerRadius: RotationRadius.small).stroke(RotationColor.hairline, lineWidth: 1))
            }
        } else {
            VStack(alignment: .leading, spacing: RotationSpace.sm) {
                MetaLabel(text: "Your selected piece")
                RotationSelectorButton(title: "Choose a piece to style") { showsPicker = true }
                    .accessibilityHint("Pick any piece from your closet")
            }
        }
    }

    private var preferences: some View {
        VStack(alignment: .leading, spacing: RotationSpace.xs) {
            Text("How do you want to style it?")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(RotationColor.ink)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: RotationSpace.xs) {
                    ForEach(StylePreference.allCases) { option in
                        let selected = stylist.preference == option
                        Button(option.title) { stylist.select(option) }
                            .font(.subheadline)
                            .foregroundStyle(selected ? RotationColor.canvas : RotationColor.ink)
                            .padding(.horizontal, RotationSpace.sm)
                            .frame(minHeight: 40)
                            .background(selected ? RotationColor.ink : Color.clear, in: Capsule())
                            .overlay(Capsule().stroke(selected ? Color.clear : RotationColor.hairline, lineWidth: 1))
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(1)
            }
        }
    }

    private var noteField: some View {
        TextField("Any preferences? E.g. something casual for dinner tonight", text: $stylist.instruction, axis: .vertical)
            .lineLimit(1...3)
            .font(.subheadline)
            .focused($noteFocused)
            .submitLabel(.done)
            .onChange(of: stylist.instruction) { _, value in
                if value.contains("\n") {
                    stylist.instruction = value.replacingOccurrences(of: "\n", with: "")
                    noteFocused = false
                }
            }
            .padding(RotationSpace.sm)
            .frame(minHeight: 48)
            .overlay(RoundedRectangle(cornerRadius: RotationRadius.small).stroke(RotationColor.hairline, lineWidth: 1))
    }

    private var styleButton: some View {
        let restyle = stylist.resultMatchesInputs && !(stylist.result?.looks.isEmpty ?? true)
        return Button {
            noteFocused = false
            Task { await stylist.style(force: restyle) }
        } label: {
            Label(restyle ? "Style it again" : "Style this for me", systemImage: "sparkles")
        }
        .buttonStyle(RotationPrimaryButton())
        .disabled(stylist.anchor == nil || stylist.isGenerating)
        .opacity(stylist.anchor == nil ? 0.4 : 1)
    }

    // MARK: Results

    @ViewBuilder
    private func results(_ items: [ClothingItem]) -> some View {
        if stylist.isGenerating {
            VStack(alignment: .leading, spacing: RotationSpace.md) {
                HStack(spacing: RotationSpace.sm) {
                    ProgressView()
                    Text("Finding the best pieces in your wardrobe")
                        .font(.subheadline)
                        .foregroundStyle(RotationColor.secondary)
                }
                ForEach(0..<2, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: RotationRadius.small)
                        .fill(RotationColor.well)
                        .frame(height: 180)
                }
                .redacted(reason: .placeholder)
                .accessibilityHidden(true)
            }
        } else if let result = stylist.result, result.anchorID == stylist.anchorID, !result.looks.isEmpty {
            VStack(alignment: .leading, spacing: RotationSpace.lg) {
                VStack(alignment: .leading, spacing: RotationSpace.xs) {
                    MetaLabel(text: "Your stylist recommends · \(result.looks.count) \(result.looks.count == 1 ? "look" : "looks")")
                    if !stylist.resultMatchesInputs {
                        Text("These looks are for your previous choices. Tap Style this for me to update them.")
                            .font(.caption)
                            .foregroundStyle(RotationColor.secondary)
                    }
                    if let analysis = result.analysis {
                        Text(analysis.summary)
                            .font(.subheadline)
                            .foregroundStyle(RotationColor.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let note = stylist.sourceNote {
                        Label(note, systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(RotationColor.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let limitation = result.limitation {
                        Text(limitation)
                            .font(.caption)
                            .foregroundStyle(RotationColor.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                ForEach(Array(result.looks.enumerated()), id: \.element.id) { index, look in
                    AnchorLookCard(
                        look: look,
                        number: index + 1,
                        anchorID: result.anchorID,
                        items: items,
                        isRefining: stylist.refining.contains(look.id),
                        isSaved: look.isSaved || outfits.savedMatching(look.draft, session: session, closet: closet.items) != nil,
                        isWorn: look.wornAt != nil || outfits.wornToday(look.draft),
                        onSave: { save(look) },
                        onWear: { wear(look) },
                        onRefine: { refiningLook = look }
                    )
                    if index < result.looks.count - 1 {
                        Rectangle().fill(RotationColor.hairline).frame(height: 1)
                    }
                }
            }
        }
        if let notice = stylist.notice {
            Text(notice)
                .font(.subheadline)
                .foregroundStyle(RotationColor.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Actions

    private func save(_ look: AnchorLook) {
        guard (try? environment.saveOutfit(look.draft)) != nil else { return }
        stylist.markSaved(lookID: look.id)
        feedback += 1
    }

    private func wear(_ look: AnchorLook) {
        guard (try? environment.markWorn(look.draft)) != nil else { return }
        stylist.markWorn(lookID: look.id)
        feedback += 1
    }
}

// MARK: - Look card

private struct AnchorLookCard: View {
    let look: AnchorLook
    let number: Int
    let anchorID: UUID
    let items: [ClothingItem]
    let isRefining: Bool
    let isSaved: Bool
    let isWorn: Bool
    var onSave: () -> Void
    var onWear: () -> Void
    var onRefine: () -> Void
    @State private var showsPairings = false

    var body: some View {
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        let resolved = look.pieces.sorted { $0.order < $1.order }.compactMap { byID[$0.itemID] }
        VStack(alignment: .leading, spacing: RotationSpace.sm) {
            VStack(alignment: .leading, spacing: 2) {
                MetaLabel(text: String(format: "Look %02d · %@", number, look.rank.title) + (look.source == .gemini ? "" : " · Non-AI"))
                Text(look.name)
                    .font(RotationFont.section)
                    .foregroundStyle(RotationColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text([look.occasion.title, look.style.isEmpty ? nil : look.style].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(RotationColor.secondary)
            }

            collage(resolved)
                .overlay {
                    if isRefining {
                        ProgressView()
                            .padding(RotationSpace.sm)
                            .background(RotationColor.canvas.opacity(0.9), in: Capsule())
                    }
                }
                .opacity(isRefining ? 0.5 : 1)

            VStack(alignment: .leading, spacing: RotationSpace.xs) {
                Text("Why it works")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(RotationColor.ink)
                Text(look.explanation)
                    .font(.subheadline)
                    .foregroundStyle(RotationColor.ink)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                if let tip = look.tips.first {
                    Label(tip, systemImage: "lightbulb")
                        .font(.caption)
                        .foregroundStyle(RotationColor.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !pairingNotes(resolved).isEmpty {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { showsPairings.toggle() }
                    } label: {
                        HStack(spacing: 4) {
                            Text("How each piece pairs")
                            Image(systemName: "chevron.down")
                                .rotationEffect(.degrees(showsPairings ? 180 : 0))
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(RotationColor.ink)
                        .frame(minHeight: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(showsPairings ? "Expanded" : "Collapsed")
                    if showsPairings {
                        ForEach(pairingNotes(resolved), id: \.0) { name, note in
                            (Text(name).fontWeight(.medium) + Text(" — \(note)"))
                                .font(.caption)
                                .foregroundStyle(RotationColor.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if !look.missingCategories.isEmpty {
                    Text("Would finish it: \(look.missingCategories.map(\.title).joined(separator: ", ").lowercased())")
                        .font(.caption)
                        .foregroundStyle(RotationColor.tertiary)
                }
                PaletteRow(names: look.palette, items: resolved)
            }
            .padding(RotationSpace.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RotationColor.well.opacity(0.6), in: RoundedRectangle(cornerRadius: RotationRadius.small))

            HStack(spacing: RotationSpace.xs) {
                action(isSaved ? "Saved" : "Save look", icon: isSaved ? "bookmark.fill" : "bookmark", action: onSave)
                    .disabled(isSaved)
                action(isWorn ? "Wearing" : "Wear", icon: isWorn ? "checkmark" : "tshirt", action: onWear)
                    .disabled(isWorn)
                action("Refine", icon: "slider.horizontal.3", action: onRefine)
            }
            .disabled(isRefining)
        }
    }

    private func collage(_ resolved: [ClothingItem]) -> some View {
        let columns = resolved.count <= 4 ? max(resolved.count, 1) : 3
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4, alignment: .top), count: columns), alignment: .leading, spacing: RotationSpace.xs) {
            ForEach(resolved) { item in
                NavigationLink(value: item.id) {
                    VStack(alignment: .leading, spacing: 4) {
                        GarmentImageView(item: item, maxPixel: 400, compactLabel: true)
                            .aspectRatio(RotationImageRatio.clothing, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: RotationRadius.small, style: .continuous))
                            .overlay(alignment: .topLeading) {
                                if item.id == anchorID {
                                    Image(systemName: "pin.fill")
                                        .font(.caption2)
                                        .foregroundStyle(RotationColor.canvas)
                                        .padding(5)
                                        .background(RotationColor.ink, in: Circle())
                                        .padding(4)
                                        .accessibilityLabel("Your selected piece")
                                }
                            }
                        Text(item.name)
                            .font(.caption2)
                            .foregroundStyle(RotationColor.secondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func pairingNotes(_ resolved: [ClothingItem]) -> [(String, String)] {
        resolved.compactMap { item in
            guard item.id != anchorID, let note = look.pairings[item.id] else { return nil }
            return (item.name, note)
        }
    }

    private func action(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(RotationColor.ink)
        .overlay(RoundedRectangle(cornerRadius: RotationRadius.small).stroke(RotationColor.hairline, lineWidth: 1))
    }
}

// MARK: - Anchor picker

private struct AnchorPickerSheet: View {
    let items: [ClothingItem]
    let selection: UUID?
    var onSelect: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        let filtered = items.filter { item in
            query.isEmpty || [item.name, item.brand ?? "", item.primaryColor ?? "", item.category.title]
                .contains { $0.localizedCaseInsensitiveContains(query) }
        }
        NavigationStack {
            List {
                ForEach(ClothingCategory.allCases) { category in
                    let group = filtered.filter { $0.category == category }
                    if !group.isEmpty {
                        Section(category.title) {
                            ForEach(group) { item in
                                Button {
                                    onSelect(item.id)
                                    dismiss()
                                } label: {
                                    HStack(spacing: RotationSpace.sm) {
                                        GarmentImageView(item: item, maxPixel: 200, showsLabel: false)
                                            .frame(width: 44, height: 56)
                                            .clipShape(RoundedRectangle(cornerRadius: RotationRadius.small))
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.name).foregroundStyle(RotationColor.ink)
                                            Text(item.detailLine)
                                                .font(.caption)
                                                .foregroundStyle(RotationColor.secondary)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        if item.id == selection {
                                            Image(systemName: "checkmark").foregroundStyle(RotationColor.ink)
                                        }
                                    }
                                }
                                .accessibilityAddTraits(item.id == selection ? .isSelected : [])
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "Search your closet")
            .scrollContentBackground(.hidden)
            .background(RotationColor.canvas)
            .navigationTitle("Choose a piece")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Refine sheet

private struct AnchorRefineSheet: View {
    let look: AnchorLook
    let anchorID: UUID?
    let items: [ClothingItem]
    var onAction: (AnchorRefineAction) -> Void
    var onOpenBuilder: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var request = ""

    var body: some View {
        let anchor = items.first { $0.id == anchorID }
        NavigationStack {
            List {
                Section {
                    ForEach(actions(anchor: anchor)) { action in
                        Button(action.title) { run(action) }
                            .foregroundStyle(RotationColor.ink)
                    }
                } header: {
                    Text("Quick changes")
                } footer: {
                    if let anchor {
                        Text("\(anchor.name) stays in the look. Only the pieces that need to change are swapped.")
                    }
                }
                Section("Describe a change") {
                    TextField("E.g. swap in something lighter for the afternoon", text: $request, axis: .vertical)
                        .lineLimit(1...3)
                    Button("Refine look") { run(.custom(request.trimmingCharacters(in: .whitespacesAndNewlines))) }
                        .disabled(request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Section {
                    Button("Open in outfit builder") {
                        dismiss()
                        onOpenBuilder()
                    }
                    .foregroundStyle(RotationColor.ink)
                }
            }
            .scrollContentBackground(.hidden)
            .background(RotationColor.canvas)
            .navigationTitle(look.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }

    /// Hides swaps that would replace the selected piece itself.
    private func actions(anchor: ClothingItem?) -> [AnchorRefineAction] {
        let all: [AnchorRefineAction] = [
            .replace(.bottom), .moreCasual, .moreElevated, .warmer, .lessLayering, .differentColors, .replace(.outerwear), .replace(.footwear),
        ]
        return all.filter { action in
            if case .replace(let role) = action, let anchor, anchor.role == role {
                return look.pieces.contains { $0.role == role && $0.itemID != anchor.id }
            }
            if action == .lessLayering {
                return look.pieces.contains { $0.role == .outerwear && $0.itemID != anchorID }
                    || look.pieces.filter { $0.role == .top }.count > 1
            }
            if case .replace(.footwear) = action {
                return items.contains { $0.role == .footwear }
            }
            return true
        }
    }

    private func run(_ action: AnchorRefineAction) {
        onAction(action)
        dismiss()
    }
}
