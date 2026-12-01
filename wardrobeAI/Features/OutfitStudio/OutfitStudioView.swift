import SwiftUI

/// The manual outfit builder: Dress me, Style this, Complete, and Occasion with locks and swaps.
/// Pushed from the AI Stylist, and opened directly when a look is handed off from Today or Saved outfits.
struct OutfitEditorView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var closet: ClosetStore
    @EnvironmentObject private var outfits: OutfitStore
    @EnvironmentObject private var profile: ProfileStore
    @EnvironmentObject private var studio: OutfitStudioModel
    @State private var showsPreferences = false
    @State private var showsAnchorPicker = false
    @State private var showsCompletePicker = false
    @State private var replacing: OutfitPieceRef?

    var body: some View {
        let items = closet.visible(to: session)
        ScrollView {
            VStack(alignment: .leading, spacing: RotationSpace.lg) {
                VStack(alignment: .leading, spacing: RotationSpace.xs) {
                    Text("Outfit builder")
                        .font(RotationFont.display)
                        .foregroundStyle(RotationColor.ink)
                    Text("Build and edit outfits by hand. Outfits use only clothes in this closet.")
                        .font(.subheadline)
                        .foregroundStyle(RotationColor.secondary)
                }
                modeRow
                modeControls(items)
                Button("Styling preferences") { showsPreferences = true }
                    .font(.subheadline.weight(.medium))
                    .frame(minHeight: 44)
                    .foregroundStyle(RotationColor.ink)
                if let draft = studio.draft {
                    canvas(draft, items: items)
                } else {
                    EmptyState(
                        title: emptyTitle,
                        message: environment.stylist.readiness(for: items).canDress
                            ? "Choose a piece to build around, or switch to Dress me."
                            : environment.stylist.readiness(for: items).guidance
                    )
                }
            }
            .padding(RotationSpace.lg)
        }
        .background(RotationColor.canvas)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showsPreferences) {
            StylingPreferencesSheet(request: $studio.request) {
                studio.refresh(items: items, profile: profile.profile)
            }
        }
        .sheet(isPresented: $showsAnchorPicker) {
            ClothingSelectionSheet(items: items, allowsMultiple: false, selection: studio.anchorID.map { [$0] } ?? []) { ids in
                studio.anchorID = ids.first
                studio.step = 0
                studio.refresh(items: items, profile: profile.profile)
            }
        }
        .sheet(isPresented: $showsCompletePicker) {
            ClothingSelectionSheet(items: items, allowsMultiple: true, selection: studio.selectedIDs) { ids in
                studio.selectedIDs = ids
                studio.step = 0
                studio.refresh(items: items, profile: profile.profile)
            }
        }
        .sheet(item: $replacing) { piece in
            let pool = items.filter { $0.role == piece.role && $0.id != piece.itemID }
            ClothingSelectionSheet(items: pool, allowsMultiple: false, selection: []) { ids in
                if let id = ids.first, let item = items.first(where: { $0.id == id }) {
                    studio.replace(pieceID: piece.id, with: item, wardrobe: items)
                }
            }
        }
        .onAppear { studio.refresh(items: items, profile: profile.profile) }
        .task(id: studio.remoteToken) {
            await studio.applyRemote(items: closet.visible(to: session), profile: profile.profile)
        }
        .onChange(of: closet.items.count) { _, _ in
            studio.refresh(items: closet.visible(to: session), profile: profile.profile)
        }
        .sensoryFeedback(.success, trigger: studio.feedback)
    }

    private var modeRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: RotationSpace.sm) {
                ForEach(StudioMode.allCases) { mode in
                    let selected = studio.mode == mode
                    Button(mode.title) {
                        studio.mode = mode
                        studio.step = 0
                        studio.refresh(items: closet.visible(to: session), profile: profile.profile)
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(selected ? RotationColor.canvas : RotationColor.ink)
                    .padding(.horizontal, RotationSpace.sm)
                    .frame(minHeight: 44)
                    .background(selected ? RotationColor.ink : Color.clear)
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private func modeControls(_ items: [ClothingItem]) -> some View {
        switch studio.mode {
        case .dressMe:
            EmptyView()
        case .styleThis:
            RotationSelectorButton(title: anchorTitle(items)) { showsAnchorPicker = true }
                .accessibilityHint("Choose the piece to style")
        case .complete:
            RotationSelectorButton(title: studio.selectedIDs.isEmpty ? "Choose pieces" : "\(studio.selectedIDs.count) selected") {
                showsCompletePicker = true
            }
            .accessibilityHint("Choose the pieces to keep")
        case .occasion:
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: RotationSpace.sm) {
                    ForEach(Occasion.allCases) { occasion in
                        let selected = studio.occasion == occasion
                        Button(occasion.title) {
                            studio.occasion = occasion
                            studio.step = 0
                            studio.refresh(items: items, profile: profile.profile)
                        }
                        .font(.subheadline)
                        .foregroundStyle(selected ? RotationColor.canvas : RotationColor.ink)
                        .padding(.horizontal, RotationSpace.sm)
                        .frame(minHeight: 44)
                        .background(selected ? RotationColor.ink : Color.clear)
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func anchorTitle(_ items: [ClothingItem]) -> String {
        if let id = studio.anchorID, let item = items.first(where: { $0.id == id }) {
            return item.name
        }
        return "Choose a piece"
    }

    private var emptyTitle: String {
        switch studio.mode {
        case .styleThis: "Choose a piece"
        case .complete: "Choose what to keep"
        default: "No outfit yet"
        }
    }

    private func canvas(_ draft: OutfitDraft, items: [ClothingItem]) -> some View {
        let saved = outfits.savedMatching(draft, session: session, closet: closet.items) != nil
        let worn = outfits.wornToday(draft)
        return VStack(alignment: .leading, spacing: RotationSpace.md) {
            OutfitCollage(
                visuals: OutfitAssembly.visuals(for: draft, in: items),
                isEditing: true,
                onSelect: { item in
                    // Selection is handled by the navigation link below via a route stored on the piece button.
                },
                onLock: { studio.toggleLock(itemID: $0) },
                onReplace: { replacing = $0 },
                onRemove: { studio.remove(pieceID: $0, wardrobe: items) }
            )
            pieceLinks(draft, items: items)
            Text(draft.name)
                .font(RotationFont.title)
                .foregroundStyle(RotationColor.ink)
            Text("\(draft.occasion.title) · \(draft.style)")
                .font(.subheadline)
                .foregroundStyle(RotationColor.secondary)
            Text(draft.explanation)
                .font(RotationFont.body)
                .foregroundStyle(RotationColor.ink)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            if let layering = draft.layering, !layering.isEmpty {
                Text(layering)
                    .font(.subheadline)
                    .foregroundStyle(RotationColor.secondary)
            }
            if let adjustments = draft.adjustments, !adjustments.isEmpty {
                Text(adjustments)
                    .font(.subheadline)
                    .foregroundStyle(RotationColor.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !studio.alternatives.isEmpty {
                SectionHeading(title: "Another combination")
                ForEach(studio.alternatives) { alternative in
                    Button(alternative.name) { studio.useAlternative(alternative) }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(RotationColor.ink)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
            }
            Button(saved ? "Saved" : "Save") {
                try? environment.saveOutfit(draft)
                studio.feedback += 1
            }
            .buttonStyle(RotationPrimaryButton())
            .disabled(saved)
            Button("Regenerate unlocked") {
                studio.regenerate(items: items)
                if studio.mode == .dressMe || studio.mode == .occasion {
                    studio.refresh(items: items, profile: profile.profile)
                }
            }
            .buttonStyle(RotationQuietButton())
            Button(worn ? "Worn today" : "Mark as worn") {
                try? environment.markWorn(draft)
                studio.feedback += 1
            }
            .buttonStyle(RotationQuietButton())
            .disabled(worn)
        }
    }

    private func pieceLinks(_ draft: OutfitDraft, items: [ClothingItem]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(draft.pieces) { piece in
                if items.contains(where: { $0.id == piece.itemID }) {
                    NavigationLink(value: piece.itemID) {
                        Text(piece.itemName.isEmpty ? piece.role.title : piece.itemName)
                            .font(.subheadline)
                            .foregroundStyle(RotationColor.ink)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                }
            }
        }
    }
}

struct StylingPreferencesSheet: View {
    @Binding var request: StylingRequest
    var onDone: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Occasion") {
                    Picker("Occasion", selection: occasionBinding) {
                        Text("Any").tag(Optional<Occasion>.none)
                        ForEach(Occasion.allCases) { occasion in
                            Text(occasion.title).tag(Optional(occasion))
                        }
                    }
                }
                Section("Aesthetic") {
                    ForEach(StyleVocabulary.aesthetics, id: \.self) { name in
                        Toggle(name, isOn: stringToggle(name, in: \.aesthetics))
                    }
                }
                Section("Colors") {
                    ForEach(StyleVocabulary.colors, id: \.self) { name in
                        Toggle(name, isOn: stringToggle(name, in: \.preferredColors))
                    }
                }
                Section("Season") {
                    Picker("Season", selection: seasonBinding) {
                        Text("Any").tag(Optional<Season>.none)
                        ForEach(Season.allCases) { season in
                            Text(season.title).tag(Optional(season))
                        }
                    }
                }
                Section("Temperature") {
                    Picker("Temperature", selection: temperatureBinding) {
                        Text("Any").tag(Optional<TemperatureFeel>.none)
                        ForEach(TemperatureFeel.allCases) { feel in
                            Text(feel.title).tag(Optional(feel))
                        }
                    }
                }
                Section("Layering") {
                    Picker("Layering", selection: $request.layering) {
                        ForEach(LayeringPreference.allCases) { preference in
                            Text(preference.title).tag(preference)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(RotationColor.canvas)
            .navigationTitle("Preferences")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onDone()
                        dismiss()
                    }
                }
            }
        }
    }

    private var occasionBinding: Binding<Occasion?> {
        Binding(get: { request.occasion }, set: { request.occasion = $0 })
    }

    private var seasonBinding: Binding<Season?> {
        Binding(get: { request.season }, set: { request.season = $0 })
    }

    private var temperatureBinding: Binding<TemperatureFeel?> {
        Binding(get: { request.temperature }, set: { request.temperature = $0 })
    }

    private func stringToggle(_ name: String, in keyPath: WritableKeyPath<StylingRequest, [String]>) -> Binding<Bool> {
        Binding(
            get: { request[keyPath: keyPath].contains(name) },
            set: { isOn in
                if isOn {
                    if !request[keyPath: keyPath].contains(name) { request[keyPath: keyPath].append(name) }
                } else {
                    request[keyPath: keyPath].removeAll { $0 == name }
                }
            }
        )
    }
}

struct ClothingSelectionSheet: View {
    let items: [ClothingItem]
    let allowsMultiple: Bool
    @State var selection: Set<UUID>
    var onDone: (Set<UUID>) -> Void
    @Environment(\.dismiss) private var dismiss

    init(items: [ClothingItem], allowsMultiple: Bool, selection: Set<UUID>, onDone: @escaping (Set<UUID>) -> Void) {
        self.items = items
        self.allowsMultiple = allowsMultiple
        _selection = State(initialValue: selection)
        self.onDone = onDone
    }

    var body: some View {
        NavigationStack {
            List(items) { item in
                Button {
                    if allowsMultiple {
                        if selection.contains(item.id) { selection.remove(item.id) } else { selection.insert(item.id) }
                    } else {
                        selection = [item.id]
                    }
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                                .foregroundStyle(RotationColor.ink)
                            Text(item.category.title)
                                .font(.caption)
                                .foregroundStyle(RotationColor.secondary)
                        }
                        Spacer()
                        if selection.contains(item.id) {
                            Image(systemName: "checkmark")
                                .foregroundStyle(RotationColor.ink)
                        }
                    }
                    .frame(minHeight: 44)
                }
            }
            .scrollContentBackground(.hidden)
            .background(RotationColor.canvas)
            .navigationTitle(allowsMultiple ? "Choose pieces" : "Choose a piece")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onDone(selection)
                        dismiss()
                    }
                    .disabled(selection.isEmpty)
                }
            }
        }
    }
}
