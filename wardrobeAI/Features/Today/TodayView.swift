import SwiftUI
import UIKit

struct TodayView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var closet: ClosetStore
    @EnvironmentObject private var outfits: OutfitStore
    @EnvironmentObject private var tabs: TabRouter
    @EnvironmentObject private var studio: OutfitStudioModel
    @EnvironmentObject private var daily: DailyEditStore
    @EnvironmentObject private var weather: WeatherService
    @Environment(\.scenePhase) private var scenePhase
    @State private var refiningLook: DailyLook?
    @State private var feedback = 0

    var body: some View {
        let items = closet.visible(to: session)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: RotationSpace.xl) {
                    header
                    occasionPicker
                    edit(items)
                    recent(items)
                }
                .padding(.horizontal, RotationSpace.lg)
                .padding(.bottom, RotationSpace.xxl)
            }
            .background(RotationColor.canvas)
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: UUID.self) { id in
                ClothingDetailView(itemID: id)
            }
            .refreshable { await weather.refresh(force: true) }
        }
        .sensoryFeedback(.success, trigger: feedback)
        .task(id: session.mode) { await daily.prepare() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await daily.prepare() } }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            Task { await daily.prepare() }
        }
        .onChange(of: weather.authorization) { _, _ in
            if weather.isAuthorized { Task { await weather.refresh() } }
        }
        .onChange(of: closet.items) { _, _ in daily.reconcileWardrobe() }
        .sheet(item: $refiningLook) { look in
            RefineLookSheet(
                look: look,
                items: items,
                onAction: { action in Task { await daily.refine(lookID: look.id, action: action) } },
                onOpenStudio: { open(look) }
            )
            .presentationDetents([.medium, .large])
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: RotationSpace.xs) {
            Text(RotationGreeting.dateLine())
                .font(.subheadline)
                .foregroundStyle(RotationColor.secondary)
            Text("Today's Edit")
                .font(RotationFont.display)
                .foregroundStyle(RotationColor.ink)
            weatherRow
            if session.mode == .demo {
                MetaLabel(text: "Demo wardrobe")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, RotationSpace.sm)
    }

    private var weatherRow: some View {
        HStack(spacing: RotationSpace.xs) {
            Image(systemName: weatherSymbol)
                .foregroundStyle(RotationColor.secondary)
            Menu {
                if weather.forecast != nil {
                    Button {
                        setManualBand(nil)
                    } label: {
                        Label("Use forecast", systemImage: weather.manualBand == nil ? "checkmark" : "location")
                    }
                }
                Section("How does it feel outside?") {
                    ForEach(TemperatureFeel.allCases) { band in
                        Button {
                            setManualBand(band)
                        } label: {
                            if weather.manualBand == band {
                                Label(band.title, systemImage: "checkmark")
                            } else {
                                Text(band.title)
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(weatherText)
                    Image(systemName: "chevron.down").font(.caption2)
                }
                .font(.subheadline)
                .foregroundStyle(RotationColor.ink)
                .frame(minHeight: 44)
            }
            if weather.status == .needsPermission {
                Button("Use local weather") { weather.requestAccess() }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(RotationColor.ink)
                    .frame(minHeight: 44)
            }
            if weather.status == .loading {
                ProgressView().controlSize(.small)
            }
        }
    }

    private var weatherText: String {
        let context = weather.context
        if weather.manualBand == nil, let forecast = weather.forecast { return forecast.summary }
        if weather.manualBand != nil { return "\(context.band.title) · set by you" }
        return "\(context.band.title) · \(context.season.title) estimate"
    }

    private var weatherSymbol: String {
        let context = weather.context
        if context.wantsRainLayer { return "cloud.rain" }
        switch context.band {
        case .cold: return "snowflake"
        case .cool: return "cloud"
        case .mild: return "cloud.sun"
        case .warm: return "sun.max"
        case .hot: return "sun.max.fill"
        }
    }

    private func setManualBand(_ band: TemperatureFeel?) {
        guard weather.manualBand != band else { return }
        weather.manualBand = band
        Task { await daily.regenerateAll() }
    }

    // MARK: Occasion

    private var occasionPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: RotationSpace.xs) {
                ForEach(Occasion.daily) { occasion in
                    let selected = daily.occasion == occasion
                    Button(occasion.title) {
                        Task { await daily.select(occasion) }
                    }
                    .font(.subheadline)
                    .foregroundStyle(selected ? RotationColor.canvas : RotationColor.ink)
                    .padding(.horizontal, RotationSpace.sm)
                    .frame(minHeight: 36)
                    .background(selected ? RotationColor.ink : Color.clear, in: Capsule())
                    .overlay(Capsule().stroke(RotationColor.hairline, lineWidth: selected ? 0 : 1))
                    .frame(minHeight: 44)
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
        .scrollClipDisabled()
    }

    // MARK: Edit

    @ViewBuilder
    private func edit(_ items: [ClothingItem]) -> some View {
        if !daily.readiness.canDress {
            VStack(alignment: .leading, spacing: RotationSpace.md) {
                EmptyState(title: "Not enough clothing yet", message: daily.readiness.guidance)
                Button("Add a piece") { tabs.tab = .add }
                    .buttonStyle(RotationPrimaryButton())
            }
        } else if let edit = daily.edit, !edit.looks.isEmpty {
            VStack(alignment: .leading, spacing: RotationSpace.lg) {
                editStatus(edit)
                ForEach(Array(edit.looks.enumerated()), id: \.element.id) { index, look in
                    LookCard(
                        look: look,
                        number: index + 1,
                        items: items,
                        isRefining: daily.refining.contains(look.id),
                        isSaved: look.isSaved || outfits.savedMatching(look.draft, session: session, closet: closet.items) != nil,
                        isWorn: look.wornAt.map(Calendar.current.isDateInToday) ?? false || outfits.wornToday(look.draft),
                        onOpen: { open(look) },
                        onSave: { save(look) },
                        onFeedback: { value in
                            daily.setFeedback(value, lookID: look.id)
                            feedback += 1
                        },
                        onRegenerate: { Task { await daily.refine(lookID: look.id, action: .fresh) } },
                        onRefine: { refiningLook = look },
                        onWear: { wear(look) }
                    )
                    if index < edit.looks.count - 1 {
                        Rectangle().fill(RotationColor.hairline).frame(height: 1)
                    }
                }
                regenerateButton
            }
            .opacity(daily.isGenerating ? 0.45 : 1)
            .overlay(alignment: .top) {
                if daily.isGenerating { generatingLabel.padding(.top, RotationSpace.xxl) }
            }
            .animation(.easeOut(duration: 0.2), value: daily.isGenerating)
        } else if daily.isGenerating {
            VStack(alignment: .leading, spacing: RotationSpace.lg) {
                generatingLabel
                ForEach(0..<3, id: \.self) { _ in LookPlaceholder() }
            }
        } else {
            VStack(alignment: .leading, spacing: RotationSpace.md) {
                EmptyState(title: "No looks yet", message: "Rotation could not put together an outfit for this occasion from the closet.")
                regenerateButton
            }
        }
    }

    private var generatingLabel: some View {
        HStack(spacing: RotationSpace.xs) {
            ProgressView().controlSize(.small)
            Text("Styling today's looks")
                .font(.subheadline)
                .foregroundStyle(RotationColor.secondary)
        }
    }

    private func editStatus(_ edit: DailyRecommendations) -> some View {
        VStack(alignment: .leading, spacing: RotationSpace.xs) {
            HStack(spacing: RotationSpace.xs) {
                Image(systemName: edit.source == .local ? "iphone" : "sparkles")
                    .font(.caption)
                MetaLabel(text: edit.source.label)
            }
            .foregroundStyle(RotationColor.secondary)
            if let notice = daily.notice ?? daily.sourceNote {
                Text(notice)
                    .font(.footnote)
                    .foregroundStyle(RotationColor.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if edit.looks.contains(where: { $0.missingCategories.contains(.shoes) }) {
                Text("No footwear in the closet yet, so these looks stop at clothing. Pick shoes you own to finish them.")
                    .font(.footnote)
                    .foregroundStyle(RotationColor.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if daily.weatherChanged {
                Button("Styled for \(edit.weather.band.title.lowercased()) weather. Restyle for \(weather.context.band.title.lowercased())") {
                    Task { await daily.regenerateAll() }
                }
                .font(.footnote.weight(.medium))
                .foregroundStyle(RotationColor.ink)
                .frame(minHeight: 44, alignment: .leading)
            }
        }
    }

    private var regenerateButton: some View {
        Button {
            Task { await daily.regenerateAll() }
        } label: {
            Label("Generate three new looks", systemImage: "arrow.triangle.2.circlepath")
        }
        .buttonStyle(RotationQuietButton())
        .overlay(Rectangle().stroke(RotationColor.hairline, lineWidth: 1))
        .disabled(daily.isGenerating)
    }

    // MARK: Actions

    private func open(_ look: DailyLook) {
        studio.load(draft: look.draft, occasion: look.occasion)
        studio.showsEditor = true
        refiningLook = nil
        tabs.tab = .studio
    }

    private func save(_ look: DailyLook) {
        guard (try? environment.saveOutfit(look.draft)) != nil else { return }
        daily.markSaved(lookID: look.id)
        feedback += 1
    }

    private func wear(_ look: DailyLook) {
        guard (try? environment.markWorn(look.draft)) != nil else { return }
        daily.markWorn(lookID: look.id)
        feedback += 1
    }

    // MARK: Recently added

    private func recent(_ items: [ClothingItem]) -> some View {
        let recent = items.sorted { $0.createdAt > $1.createdAt }.prefix(8)
        return VStack(alignment: .leading, spacing: RotationSpace.md) {
            SectionHeading(title: "Recently added")
            if recent.isEmpty {
                Text("Pieces you add will show up here.")
                    .font(.subheadline)
                    .foregroundStyle(RotationColor.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: RotationSpace.md) {
                        ForEach(Array(recent)) { item in
                            NavigationLink(value: item.id) {
                                ClothingTile(item: item)
                                    .frame(width: 150)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Look card

private struct LookCard: View {
    let look: DailyLook
    let number: Int
    let items: [ClothingItem]
    let isRefining: Bool
    let isSaved: Bool
    let isWorn: Bool
    var onOpen: () -> Void
    var onSave: () -> Void
    var onFeedback: (LookFeedback) -> Void
    var onRegenerate: () -> Void
    var onRefine: () -> Void
    var onWear: () -> Void

    var body: some View {
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        let resolved = look.pieces.sorted { $0.order < $1.order }.compactMap { byID[$0.itemID] }
        VStack(alignment: .leading, spacing: RotationSpace.md) {
            HStack(alignment: .top, spacing: RotationSpace.md) {
                Button(action: onOpen) {
                    LookComposition(items: resolved)
                }
                .buttonStyle(.plain)
                .containerRelativeFrame(.horizontal) { width, _ in width * 0.42 }
                .accessibilityLabel("Open look \(number) in the outfit builder: \(resolved.map(\.name).joined(separator: ", "))")

                VStack(alignment: .leading, spacing: RotationSpace.xs) {
                    MetaLabel(text: String(format: "Look %02d", number))
                    Text(look.name)
                        .font(RotationFont.section)
                        .foregroundStyle(RotationColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(look.intent.title) · \(look.occasion.title)")
                        .font(.subheadline)
                        .foregroundStyle(RotationColor.secondary)
                    Text(look.explanation)
                        .font(.subheadline)
                        .foregroundStyle(RotationColor.ink)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                    PaletteRow(names: look.palette, items: resolved)
                        .padding(.top, RotationSpace.xxs)
                    actions
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .overlay {
                if isRefining {
                    ProgressView()
                        .padding(RotationSpace.sm)
                        .background(RotationColor.canvas.opacity(0.9), in: Capsule())
                }
            }
            .opacity(isRefining ? 0.5 : 1)

            Button(action: onWear) {
                Label(isWorn ? "Wearing today" : "Wear today", systemImage: isWorn ? "checkmark" : "tshirt")
            }
            .buttonStyle(RotationQuietButton())
            .overlay(Rectangle().stroke(RotationColor.hairline, lineWidth: 1))
            .disabled(isWorn || isRefining)
        }
        .sensoryFeedback(.selection, trigger: look.feedback)
    }

    private var actions: some View {
        HStack(spacing: 0) {
            icon(isSaved ? "bookmark.fill" : "bookmark", label: isSaved ? "Saved" : "Save outfit", action: onSave)
                .disabled(isSaved)
            icon(look.feedback == .liked ? "hand.thumbsup.fill" : "hand.thumbsup", label: "Like") { onFeedback(.liked) }
            icon(look.feedback == .disliked ? "hand.thumbsdown.fill" : "hand.thumbsdown", label: "Dislike") { onFeedback(.disliked) }
            icon("arrow.triangle.2.circlepath", label: "Regenerate this look", action: onRegenerate)
            icon("slider.horizontal.3", label: "Refine this look", action: onRefine)
        }
        .disabled(isRefining)
        .padding(.leading, -8)
    }

    private func icon(_ name: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.body)
                .foregroundStyle(RotationColor.ink)
                .frame(width: 36, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Upper-body pieces on top, bottoms underneath, like a flat lay.
private struct LookComposition: View {
    let items: [ClothingItem]

    var body: some View {
        let upper = items.filter { $0.role == .outerwear || $0.role == .top }
        let lower = items.filter { $0.role == .bottom }
        let extra = items.filter { $0.role == .footwear || $0.role == .accessory }
        VStack(spacing: 2) {
            row(upper)
                .frame(maxHeight: .infinity)
            if !lower.isEmpty {
                row(lower)
                    .frame(maxHeight: .infinity)
            }
            if !extra.isEmpty {
                row(extra)
                    .frame(height: 56)
            }
        }
        .aspectRatio(3.0 / 4.6, contentMode: .fit)
        .background(RotationColor.well)
        .clipShape(RoundedRectangle(cornerRadius: RotationRadius.small, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: RotationRadius.small, style: .continuous).stroke(RotationColor.hairline, lineWidth: 1))
    }

    private func row(_ pieces: [ClothingItem]) -> some View {
        HStack(spacing: 2) {
            ForEach(pieces) { item in
                GarmentImageView(item: item, maxPixel: 500, compactLabel: true)
            }
        }
    }
}

struct PaletteRow: View {
    let names: [String]
    let items: [ClothingItem]

    var body: some View {
        let swatches = names.prefix(4).map { name in
            (name, PaletteColor.color(named: name, items: items))
        }
        HStack(spacing: 6) {
            ForEach(swatches, id: \.0) { name, color in
                Circle()
                    .fill(color ?? RotationColor.well)
                    .frame(width: 14, height: 14)
                    .overlay(Circle().stroke(RotationColor.hairline, lineWidth: 1))
            }
            Text(names.prefix(4).joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(RotationColor.tertiary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Palette: \(names.joined(separator: ", "))")
    }
}

enum PaletteColor {
    static func color(named name: String, items: [ClothingItem]) -> Color? {
        if let hex = items.first(where: { $0.primaryColor?.caseInsensitiveCompare(name) == .orderedSame })?.colorHex,
           let color = Color(hex: hex) {
            return color
        }
        let key = name.lowercased()
        let table: [(String, Color)] = [
            ("charcoal", Color(red: 0.25, green: 0.25, blue: 0.26)),
            ("black", Color(red: 0.1, green: 0.1, blue: 0.1)),
            ("white", Color(red: 0.97, green: 0.97, blue: 0.95)),
            ("ivory", Color(red: 0.96, green: 0.94, blue: 0.88)),
            ("cream", Color(red: 0.95, green: 0.91, blue: 0.82)),
            ("beige", Color(red: 0.86, green: 0.79, blue: 0.67)),
            ("khaki", Color(red: 0.76, green: 0.69, blue: 0.53)),
            ("tan", Color(red: 0.78, green: 0.64, blue: 0.47)),
            ("taupe", Color(red: 0.57, green: 0.51, blue: 0.45)),
            ("camel", Color(red: 0.76, green: 0.6, blue: 0.42)),
            ("brown", Color(red: 0.42, green: 0.29, blue: 0.2)),
            ("light blue", Color(red: 0.64, green: 0.76, blue: 0.88)),
            ("navy", Color(red: 0.12, green: 0.17, blue: 0.3)),
            ("blue", Color(red: 0.25, green: 0.4, blue: 0.65)),
            ("olive", Color(red: 0.43, green: 0.43, blue: 0.25)),
            ("green", Color(red: 0.2, green: 0.4, blue: 0.27)),
            ("grey", Color(red: 0.6, green: 0.6, blue: 0.6)),
            ("gray", Color(red: 0.6, green: 0.6, blue: 0.6)),
            ("burgundy", Color(red: 0.45, green: 0.12, blue: 0.18)),
            ("red", Color(red: 0.72, green: 0.18, blue: 0.18)),
            ("pink", Color(red: 0.92, green: 0.7, blue: 0.74)),
            ("purple", Color(red: 0.42, green: 0.3, blue: 0.55)),
            ("yellow", Color(red: 0.93, green: 0.8, blue: 0.35)),
            ("orange", Color(red: 0.9, green: 0.5, blue: 0.2)),
            ("rust", Color(red: 0.7, green: 0.33, blue: 0.18)),
        ]
        return table.first { key.contains($0.0) }?.1
    }
}

private extension Color {
    init?(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).lowercased()
        guard cleaned.count == 6, let value = UInt32(cleaned, radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 0xff) / 255,
            green: Double((value >> 8) & 0xff) / 255,
            blue: Double(value & 0xff) / 255
        )
    }
}

private struct LookPlaceholder: View {
    var body: some View {
        HStack(alignment: .top, spacing: RotationSpace.md) {
            RoundedRectangle(cornerRadius: RotationRadius.small)
                .fill(RotationColor.well)
                .aspectRatio(3.0 / 4.6, contentMode: .fit)
                .containerRelativeFrame(.horizontal) { width, _ in width * 0.42 }
            VStack(alignment: .leading, spacing: RotationSpace.sm) {
                ForEach([0.3, 0.8, 0.5, 1.0, 0.9], id: \.self) { fraction in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(RotationColor.well)
                        .frame(height: 12)
                        .containerRelativeFrame(.horizontal) { width, _ in width * 0.45 * fraction }
                }
            }
        }
        .redacted(reason: .placeholder)
        .accessibilityHidden(true)
    }
}

// MARK: - Refine sheet

private struct RefineLookSheet: View {
    let look: DailyLook
    let items: [ClothingItem]
    var onAction: (RefineAction) -> Void
    var onOpenStudio: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var keep: Set<UUID> = []

    var body: some View {
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        NavigationStack {
            List {
                if look.layering != nil || look.weatherNote != nil {
                    Section("Notes") {
                        if let layering = look.layering {
                            Text(layering).font(.subheadline)
                        }
                        if let note = look.weatherNote {
                            Text(note).font(.subheadline).foregroundStyle(RotationColor.secondary)
                        }
                    }
                }
                Section("Adjust") {
                    ForEach(adjustments) { action in
                        Button(action.title) { run(action) }
                            .foregroundStyle(RotationColor.ink)
                    }
                }
                Section {
                    ForEach(look.pieces) { piece in
                        let selected = keep.contains(piece.itemID)
                        Button {
                            if selected { keep.remove(piece.itemID) } else { keep.insert(piece.itemID) }
                        } label: {
                            HStack(spacing: RotationSpace.sm) {
                                if let item = byID[piece.itemID] {
                                    GarmentImageView(item: item, maxPixel: 200, showsLabel: false)
                                        .frame(width: 44, height: 56)
                                        .clipShape(RoundedRectangle(cornerRadius: RotationRadius.small))
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(piece.itemName).foregroundStyle(RotationColor.ink)
                                    Text(piece.role.title).font(.caption).foregroundStyle(RotationColor.secondary)
                                }
                                Spacer()
                                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(RotationColor.ink)
                            }
                        }
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                    Button("Keep selected, restyle the rest") { run(.keep(keep)) }
                        .disabled(keep.isEmpty || keep.count == look.pieces.count)
                } header: {
                    Text("Keep pieces")
                }
                Section {
                    Button("Open in outfit builder") {
                        dismiss()
                        onOpenStudio()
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

    private var adjustments: [RefineAction] {
        [.moreCasual, .moreElevated, .warmer, .lighter, .differentColors, .replace(.outerwear), .replace(.top), .replace(.bottom)]
    }

    private func run(_ action: RefineAction) {
        onAction(action)
        dismiss()
    }
}
