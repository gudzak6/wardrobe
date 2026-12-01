import Combine
import Foundation

/// Owns the AI Stylist: three looks built around one selected garment, with a per-request cache.
@MainActor
final class PersonalStylistStore: ObservableObject {
    @Published private(set) var anchorID: UUID?
    @Published var preference: StylePreference = .aiDecides
    @Published var instruction = ""
    @Published private(set) var result: AnchorStyling?
    @Published private(set) var isGenerating = false
    @Published private(set) var refining: Set<UUID> = []
    @Published private(set) var notice: String?

    private let repository: any DailyEditRepository
    private let session: SessionStore
    private let closet: ClosetStore
    private let outfits: OutfitStore
    private let profile: ProfileStore
    private let weather: WeatherService
    private let stylist = AnchorStylist()
    private let defaults: UserDefaults
    private var cache: [String: AnchorStyling]
    private var inFlight: (key: String, task: Task<Void, Never>)?
    private var restyles = 0
    private var activeGenerations = 0

    init(
        repository: any DailyEditRepository,
        session: SessionStore,
        closet: ClosetStore,
        outfits: OutfitStore,
        profile: ProfileStore,
        weather: WeatherService,
        defaults: UserDefaults = .standard
    ) {
        self.repository = repository
        self.session = session
        self.closet = closet
        self.outfits = outfits
        self.profile = profile
        self.weather = weather
        self.defaults = defaults
        cache = Self.loadCache(defaults)
        if let stored = defaults.string(forKey: Keys.anchor), let id = UUID(uuidString: stored) {
            anchorID = id
        }
    }

    var ownerKey: String { session.visibleOwnerKeys.sorted().joined(separator: "+") }

    var items: [ClothingItem] { closet.visible(to: session).filter { $0.status == .active } }

    var anchor: ClothingItem? {
        guard let anchorID else { return nil }
        return items.first { $0.id == anchorID }
    }

    var readiness: WardrobeReadiness { stylist.base.readiness(for: items) }

    /// True when the visible result was styled for the current anchor, preference, and note.
    var resultMatchesInputs: Bool {
        guard let result else { return false }
        return result.anchorID == anchorID && result.preference == preference
            && Self.normalized(result.instruction) == Self.normalized(instruction)
    }

    var sourceNote: String? {
        switch result?.source {
        case .local: "Non-AI suggestions. AI styling was unavailable, so Rotation's on-device rules paired these from your closet."
        case .mixed: "Some looks are non-AI suggestions from Rotation's on-device rules."
        default: nil
        }
    }

    // MARK: Inputs

    func select(anchor id: UUID) {
        guard id != anchorID else { return }
        anchorID = id
        defaults.set(id.uuidString, forKey: Keys.anchor)
        notice = nil
        result = cache[key(anchor: id)]
    }

    func select(_ next: StylePreference) {
        guard next != preference else { return }
        preference = next
        if let anchorID, let cached = cache[key(anchor: anchorID)] { result = cached }
    }

    /// Selects a piece from elsewhere in the app and styles it right away (cached results return instantly).
    func begin(anchor id: UUID) {
        select(anchor: id)
        Task { await style() }
    }

    /// Restores the previous result when returning to the tab, without calling Gemini.
    func prepare() {
        if let anchorID, !items.contains(where: { $0.id == anchorID }) {
            clearAnchor()
        }
        if result == nil, let anchorID { result = cache[key(anchor: anchorID)] }
        reconcileWardrobe()
    }

    // MARK: Generation

    /// Uses the cache for an identical request unless `force` asks for a fresh set.
    func style(force: Bool = false) async {
        guard let anchorID else { return }
        let key = key(anchor: anchorID)
        if !force, let cached = cache[key], cached.source != .local {
            recordCache(hit: true)
            result = cached
            notice = nil
            return
        }
        recordCache(hit: false)
        if let inFlight, inFlight.key == key {
            await inFlight.task.value
            return
        }
        if force { restyles += 1 }
        let previous = force && resultMatchesInputs ? result?.looks ?? [] : []
        let task = Task { await self.perform(key: key, anchorID: anchorID, previous: previous) }
        inFlight = (key, task)
        await task.value
        if inFlight?.key == key { inFlight = nil }
    }

    private func perform(key: String, anchorID: UUID, previous: [AnchorLook]) async {
        let started = Date()
        activeGenerations += 1
        isGenerating = true
        defer {
            activeGenerations -= 1
            isGenerating = activeGenerations > 0
        }
        let wardrobe = items
        let targetPreference = preference
        let note = Self.normalized(instruction)
        guard wardrobe.contains(where: { $0.id == anchorID }), readiness.canDress else {
            notice = "Add a few more pieces so the stylist has something to pair with."
            return
        }
        if weather.isAuthorized { await weather.refresh() }
        let context = weather.context
        var history = personalization(wardrobe)
        history.previousSuggestions = previous.map { .init(name: $0.name, itemIds: $0.itemIDs.map(\.uuidString)) }

        var looks: [AnchorLook] = []
        var analysis: AnchorAnalysis?
        var limitation: String?
        var model: String?
        if let envelope = await GeminiGateway.anchorLooks(
            items: wardrobe, anchorID: anchorID, preference: targetPreference, instruction: note,
            weather: context, profile: profile.profile, history: history
        ) {
            looks = stylist.validate(envelope.outfits, anchorID: anchorID, items: wardrobe, preference: targetPreference)
            if !looks.isEmpty {
                analysis = stylist.analysis(envelope.analysis)
                model = envelope.model
                if looks.count < AnchorLookRank.allCases.count {
                    limitation = envelope.limitation?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
                        ?? "Your closet supports \(looks.count == 1 ? "one strong look" : "\(looks.count) strong looks") with this piece right now."
                }
            }
        }
        if looks.isEmpty, let reused = cachedAI(anchorID: anchorID, preference: targetPreference, note: note) {
            StylistTiming.log("cache-reuse", [
                "anchor": anchorID.uuidString, "ms": Self.milliseconds(since: started), "hitRate": cacheRate,
            ])
            result = reused
            notice = nil
            return
        }
        if looks.isEmpty {
            looks = stylist.localLooks(
                anchorID: anchorID, items: wardrobe, preference: targetPreference, weather: context,
                profile: profile.profile, history: history, avoiding: previous.map(\.signature),
                seed: DailyStylist().dayIndex() + restyles * 7
            )
            if looks.isEmpty {
                notice = "Nothing in your closet pairs with this piece yet. Try adding another top, bottom, or shoes."
                return
            }
            if looks.count < AnchorLookRank.allCases.count {
                limitation = "Only \(looks.count) distinct \(looks.count == 1 ? "combination" : "combinations") fit this piece in your current closet."
            }
        }

        let styled = AnchorStyling(
            anchorID: anchorID,
            preference: targetPreference,
            instruction: note,
            analysis: analysis,
            looks: looks,
            limitation: limitation,
            weather: context,
            generatedAt: .now,
            wardrobeVersion: DailyKey.wardrobeVersion(wardrobe),
            model: model,
            styleKey: styleFingerprint
        )
        StylistTiming.log("generated", [
            "source": styled.source.rawValue, "looks": "\(looks.count)",
            "ms": Self.milliseconds(since: started), "hitRate": cacheRate,
        ])
        store(styled, key: key)
        guard anchorID == self.anchorID else { return }
        result = styled
        notice = nil
    }

    // MARK: Refinement

    func refine(lookID: UUID, action: AnchorRefineAction) async {
        guard let current = result, let look = current.looks.first(where: { $0.id == lookID }),
              !refining.contains(lookID) else { return }
        refining.insert(lookID)
        defer { refining.remove(lookID) }

        let anchorID = current.anchorID
        let wardrobe = items
        let others = current.looks.filter { $0.id != lookID }
        let replaced: [UUID]
        var keep: Set<UUID> = [anchorID]
        if case .replace(let role) = action {
            replaced = look.pieces.filter { $0.role == role && $0.itemID != anchorID }.map(\.itemID)
            keep.formUnion(look.pieces.filter { $0.role != role }.map(\.itemID))
        } else {
            replaced = []
        }
        if !replaced.isEmpty { record(.replaced, look: look, itemIDs: replaced) }

        let refinement = GeminiGateway.AnchorRefinement(
            rank: look.rank.rawValue,
            instruction: action.instruction,
            current: look.pieces.map { .init(itemId: $0.itemID.uuidString, role: $0.role.rawValue) },
            keepIDs: keep.map(\.uuidString),
            avoidIDs: replaced.map(\.uuidString),
            otherLookIDs: others.flatMap(\.itemIDs).map(\.uuidString)
        )
        var next: AnchorLook?
        if let envelope = await GeminiGateway.anchorLooks(
            items: wardrobe, anchorID: anchorID, preference: current.preference, instruction: current.instruction,
            weather: current.weather, profile: profile.profile, history: personalization(wardrobe), refinement: refinement
        ) {
            next = stylist.validate(
                envelope.outfits, anchorID: anchorID, items: wardrobe, preference: current.preference,
                ranks: [look.rank], keep: keep, avoid: Set(replaced)
            ).first { candidate in
                candidate.signature != look.signature && !others.contains { $0.signature == candidate.signature }
            }
        }
        if next == nil {
            next = stylist.refineLocally(
                look, action: action, anchorID: anchorID, items: wardrobe, weather: current.weather,
                profile: profile.profile, others: others, seed: DailyStylist().dayIndex() + Int.random(in: 1...40)
            )
        }
        guard var refined = next else {
            notice = "No other combination in your closet fits that change."
            return
        }
        refined.id = look.id
        refined.rank = look.rank
        guard var latest = result, latest.anchorID == anchorID,
              let index = latest.looks.firstIndex(where: { $0.id == lookID }) else { return }
        latest.looks[index] = refined
        result = latest
        notice = nil
        store(latest, key: key(for: latest))
    }

    // MARK: Feedback

    func markSaved(lookID: UUID) {
        update(lookID) { look in
            guard !look.isSaved else { return }
            look.isSaved = true
            record(.saved, look: look, itemIDs: look.itemIDs)
        }
    }

    func markWorn(lookID: UUID) {
        update(lookID) { look in
            guard look.wornAt == nil else { return }
            look.wornAt = .now
            record(.worn, look: look, itemIDs: look.itemIDs)
        }
    }

    private func update(_ lookID: UUID, _ change: (inout AnchorLook) -> Void) {
        guard var current = result, let index = current.looks.firstIndex(where: { $0.id == lookID }) else { return }
        change(&current.looks[index])
        result = current
        store(current, key: key(for: current))
    }

    private func record(_ kind: FeedbackKind, look: AnchorLook, itemIDs: [UUID]) {
        let byID = Dictionary(uniqueKeysWithValues: closet.items.map { ($0.id, $0) })
        let resolved = itemIDs.compactMap { byID[$0] }
        let signal = StyleSignal(
            kind: kind,
            lookName: look.name,
            itemIDs: itemIDs,
            colors: resolved.compactMap(\.primaryColor),
            styleTags: Array(Set(resolved.flatMap(\.styleTags))),
            createdAt: .now
        )
        try? repository.record(signal, ownerKey: ownerKey, lookID: look.id)
    }

    // MARK: Wardrobe and session changes

    /// Drops looks that reference archived or deleted pieces instead of re-calling Gemini.
    func reconcileWardrobe() {
        guard var current = result else { return }
        let active = Set(items.map(\.id))
        guard active.contains(current.anchorID) else {
            clearAnchor()
            return
        }
        let kept = current.looks.filter { $0.itemIDs.allSatisfy(active.contains) }
        guard kept.count != current.looks.count else { return }
        current.looks = kept
        result = kept.isEmpty ? nil : current
    }

    func resetForSessionChange() {
        result = nil
        notice = nil
        anchorID = nil
        instruction = ""
        preference = .aiDecides
        defaults.removeObject(forKey: Keys.anchor)
    }

    func removeAll() {
        resetForSessionChange()
        cache = [:]
        defaults.removeObject(forKey: Keys.cache)
    }

    private func clearAnchor() {
        anchorID = nil
        result = nil
        defaults.removeObject(forKey: Keys.anchor)
    }

    // MARK: Cache

    func key(anchor: UUID) -> String {
        Self.cacheKey(
            owner: ownerKey, anchorID: anchor, preference: preference, instruction: instruction,
            wardrobeVersion: DailyKey.wardrobeVersion(items), day: DailyKey.day(), weather: weather.context.band,
            style: styleFingerprint
        )
    }

    private func key(for styling: AnchorStyling) -> String {
        Self.cacheKey(
            owner: ownerKey, anchorID: styling.anchorID, preference: styling.preference, instruction: styling.instruction,
            wardrobeVersion: styling.wardrobeVersion, day: DailyKey.day(styling.generatedAt), weather: styling.weather.band,
            style: styling.styleKey
        )
    }

    /// An earlier AI result for this piece, used when Gemini does not answer. Local results are never returned here.
    private func cachedAI(anchorID: UUID, preference: StylePreference, note: String) -> AnchorStyling? {
        let version = DailyKey.wardrobeVersion(items)
        let band = weather.context.band
        return cache.values
            .filter { styling in
                styling.source == .gemini && styling.anchorID == anchorID && styling.preference == preference
                    && Self.normalized(styling.instruction) == note && styling.wardrobeVersion == version
                    && styling.styleKey == styleFingerprint
            }
            .sorted { lhs, rhs in
                let leftMatches = lhs.weather.band == band
                let rightMatches = rhs.weather.band == band
                if leftMatches != rightMatches { return leftMatches }
                return lhs.generatedAt > rhs.generatedAt
            }
            .first
    }

    private var styleFingerprint: String {
        (profile.profile.aesthetics + profile.profile.preferredColors).map { $0.lowercased() }.sorted().joined(separator: ",")
    }

    private var cacheHits = 0
    private var cacheMisses = 0

    private var cacheRate: String {
        let total = cacheHits + cacheMisses
        guard total > 0 else { return "0" }
        return String(format: "%.2f", Double(cacheHits) / Double(total))
    }

    private func recordCache(hit: Bool) {
        if hit { cacheHits += 1 } else { cacheMisses += 1 }
        StylistTiming.log(hit ? "cache-hit" : "cache-miss", ["hitRate": cacheRate])
    }

    nonisolated static func milliseconds(since start: Date) -> String {
        String(Int(Date().timeIntervalSince(start) * 1000))
    }

    nonisolated static func cacheKey(
        owner: String, anchorID: UUID, preference: StylePreference, instruction: String,
        wardrobeVersion: String, day: String, weather: TemperatureFeel, style: String = ""
    ) -> String {
        [owner, anchorID.uuidString, preference.rawValue, normalized(instruction).lowercased(), wardrobeVersion, day, weather.rawValue, style]
            .joined(separator: "|")
    }

    nonisolated static func normalized(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private func store(_ styling: AnchorStyling, key: String) {
        cache[key] = styling
        let today = DailyKey.day()
        cache = cache.filter { $0.key.contains("|\(today)|") }
        if cache.count > Self.cacheLimit {
            let newest = cache.sorted { $0.value.generatedAt > $1.value.generatedAt }.prefix(Self.cacheLimit)
            cache = Dictionary(uniqueKeysWithValues: newest.map { ($0.key, $0.value) })
        }
        if let data = try? JSONEncoder().encode(cache) {
            defaults.set(data, forKey: Keys.cache)
        }
    }

    private static func loadCache(_ defaults: UserDefaults) -> [String: AnchorStyling] {
        guard let data = defaults.data(forKey: Keys.cache),
              let cache = try? JSONDecoder().decode([String: AnchorStyling].self, from: data) else { return [:] }
        let today = DailyKey.day()
        return cache.filter { $0.key.contains("|\(today)|") }
    }

    private func personalization(_ wardrobe: [ClothingItem]) -> PersonalizationPayload {
        stylist.daily.personalization(
            items: wardrobe,
            outfits: outfits.visible(to: session, closet: closet.items),
            wearEvents: outfits.wearEvents,
            signals: (try? repository.signals(ownerKey: ownerKey, limit: 120)) ?? [],
            profile: profile.profile
        )
    }

    private static let cacheLimit = 12

    private enum Keys {
        static let cache = "rotation.stylist.cache.v1"
        static let anchor = "rotation.stylist.anchor.v1"
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

enum StylistTiming {
    static func log(_ name: String, _ fields: [String: String]) {
        let details = fields.map { "\($0.key)=\($0.value)" }.sorted().joined(separator: " ")
        print("stylist \(name) \(details)")
    }
}
