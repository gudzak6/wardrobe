import Combine
import Foundation

/// Owns the Today edit: one cached set of three looks per user, day, and occasion.
@MainActor
final class DailyEditStore: ObservableObject {
    @Published private(set) var edit: DailyRecommendations?
    @Published private(set) var isGenerating = false
    @Published private(set) var isRefreshing = false
    @Published private(set) var refining: Set<UUID> = []
    @Published private(set) var notice: String?
    @Published private(set) var occasion: Occasion

    private let repository: any DailyEditRepository
    private let session: SessionStore
    private let closet: ClosetStore
    private let outfits: OutfitStore
    private let profile: ProfileStore
    let weather: WeatherService
    private let stylist = DailyStylist()
    private let defaults: UserDefaults
    private var inFlight: (key: String, task: Task<Void, Never>)?
    private var userID: String?
    private var regenerations = 0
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
        occasion = Self.storedOccasion(defaults) ?? .everyday
    }

    var ownerKey: String { session.visibleOwnerKeys.sorted().joined(separator: "+") }

    private var items: [ClothingItem] { closet.visible(to: session) }

    private var cacheKey: String { "\(ownerKey)|\(DailyKey.day())|\(occasion.rawValue)" }

    var readiness: WardrobeReadiness { stylist.base.readiness(for: items) }

    /// True when the cached looks were styled for a different temperature than today's best reading.
    var weatherChanged: Bool {
        guard let edit, !isGenerating else { return false }
        return edit.weather.band != weather.context.band
    }

    // MARK: Loading

    /// Shows a cached or on-device edit immediately, then replaces it when today's AI edit arrives.
    func prepare() async {
        let stored = Self.storedOccasion(defaults) ?? .everyday
        if stored != occasion { occasion = stored }
        ensureVisible()
        if userID == nil { userID = await GeminiGateway.currentUserID() }
        await refreshAI(force: false)
    }

    func select(_ next: Occasion) async {
        guard next != occasion else { return }
        occasion = next
        defaults.set("\(DailyKey.day())|\(next.rawValue)", forKey: Keys.occasion)
        edit = nil
        await prepare()
    }

    func regenerateAll() async {
        regenerations += 1
        guard aiAttempts < DailyEditMerge.aiAttemptLimit else {
            notice = "Today's AI restyles are used. These looks were styled on this device."
            StylistTiming.log("fallback-activation", ["reason": "limit"])
            return
        }
        await refreshAI(force: true)
    }

    /// Puts today's saved edit, or a new on-device edit, on screen before any network call.
    private func ensureVisible() {
        let day = DailyKey.day()
        if let edit, edit.day == day, edit.occasion == occasion, edit.ownerKey == ownerKey, !edit.looks.isEmpty {
            reconcileWardrobe()
            return
        }
        if let cached = try? repository.fetch(userID: resolvedUserID, ownerKey: ownerKey, day: day, occasion: occasion), !cached.looks.isEmpty {
            edit = cached
            notice = nil
            StylistTiming.log("daily-cache-hit", ["day": day, "occasion": occasion.rawValue, "source": cached.source.rawValue])
            reconcileWardrobe()
            return
        }
        publishLocal(weather: weather.context, replacing: [])
    }

    private func refreshAI(force: Bool) async {
        let key = cacheKey + (force ? "|force" : "")
        if let inFlight, inFlight.key == key {
            await inFlight.task.value
            return
        }
        let task = Task { await self.performRefresh(force: force) }
        inFlight = (key, task)
        await task.value
        if inFlight?.key == key { inFlight = nil }
    }

    private func performRefresh(force: Bool) async {
        let started = Date()
        activeGenerations += 1
        isRefreshing = true
        defer {
            activeGenerations -= 1
            isRefreshing = activeGenerations > 0
            isGenerating = false
        }
        guard readiness.canDress else {
            edit = nil
            notice = nil
            return
        }
        if weather.isAuthorized { await weather.refresh() }
        let context = weather.context
        let targetOccasion = occasion
        let owner = ownerKey
        let day = DailyKey.day()
        guard targetOccasion == occasion, owner == ownerKey else { return }

        let weatherChanged = edit.map { $0.weather.band != context.band } ?? false
        let wardrobe = items
        var history = personalization(wardrobe)
        history.previousSuggestions = (edit?.looks ?? []).map { .init(name: $0.name, itemIds: $0.itemIDs.map(\.uuidString)) }
        await ClosetSync.syncDailyContext(profile: profile.profile, weather: context, history: history)
        if !force, let edit, edit.source == .gemini, !weatherChanged, edit.day == day {
            return
        }
        if (force || weatherChanged) && aiAttempts >= DailyEditMerge.aiAttemptLimit {
            notice = "Today's AI restyles are used. These looks were styled on this device."
            StylistTiming.log("fallback-activation", ["reason": "limit"])
            return
        }
        if edit == nil || edit?.looks.isEmpty == true {
            publishLocal(weather: context, replacing: [])
        }

        let intents = StylingIntent.allCases
        StylistTiming.log("ai-request-started", ["force": force ? "1" : "0", "occasion": targetOccasion.rawValue])
        let scheduled = await GeminiGateway.scheduledDaily(
            occasion: targetOccasion,
            weather: context,
            profile: profile.profile,
            history: history,
            intents: intents,
            force: force || weatherChanged
        )
        let validated = stylist.validate(
            scheduled?.outfits ?? [],
            intents: intents,
            items: wardrobe,
            occasion: targetOccasion,
            weather: context
        )
        if scheduled?.source == "gemini", !validated.isEmpty {
            let adopted = DailyEditMerge.adopt(validated, keeping: edit?.looks ?? [])
            let looks = adopted.isEmpty ? validated : adopted
            publish(looks, weather: context, model: scheduled?.model, day: day, occasion: targetOccasion, owner: owner)
            if force || weatherChanged { recordAIAttempt() }
            notice = nil
            StylistTiming.log("ai-recovered", [
                "source": edit?.source.rawValue ?? "gemini",
                "ms": PersonalStylistStore.milliseconds(since: started),
            ])
            return
        }

        let reason = scheduled?.skipped ?? (scheduled == nil ? "unreachable" : "invalid-response")
        StylistTiming.log("fallback-activation", ["reason": reason, "ms": PersonalStylistStore.milliseconds(since: started)])
        if edit?.looks.isEmpty != false {
            publishLocal(weather: context, replacing: [])
        }
    }

    private func publishLocal(weather: WeatherContext, replacing previous: [DailyLook]) {
        let wardrobe = items
        guard readiness.canDress else { return }
        let history = personalization(wardrobe)
        let intents = StylingIntent.allCases
        let existing = previous.filter { $0.isSaved || $0.wornAt != nil }
        let missing = intents.filter { intent in !existing.contains { $0.intent == intent } }
        var looks = existing
        looks += stylist.localLooks(
            items: wardrobe, occasion: occasion, weather: weather, profile: profile.profile,
            history: history, intents: missing, existing: existing,
            seed: stylist.dayIndex() + regenerations * 3
        )
        let request = stylist.request(occasion: occasion, weather: weather, profile: profile.profile)
        looks = stylist.diversify(looks, items: wardrobe, request: request)
            .sorted { (intents.firstIndex(of: $0.intent) ?? 0) < (intents.firstIndex(of: $1.intent) ?? 0) }
        publish(Array(looks.prefix(3)), weather: weather, model: nil, day: DailyKey.day(), occasion: occasion, owner: ownerKey)
        StylistTiming.log("fallback-activation", ["reason": "shown", "looks": "\(looks.count)"])
    }

    private func publish(_ looks: [DailyLook], weather: WeatherContext, model: String?, day: String, occasion: Occasion, owner: String) {
        let result = DailyRecommendations(
            userID: resolvedUserID,
            ownerKey: owner,
            day: day,
            occasion: occasion,
            weather: weather,
            looks: looks,
            generatedAt: .now,
            wardrobeVersion: DailyKey.wardrobeVersion(items),
            model: model
        )
        try? repository.save(result)
        try? repository.pruneBefore(day: day)
        guard occasion == self.occasion, owner == ownerKey else { return }
        edit = result
        isGenerating = false
    }

    private var attemptsKey: String { "rotation.daily.aiAttempts.\(DailyKey.day())" }
    private var aiAttempts: Int { defaults.integer(forKey: attemptsKey) }
    private func recordAIAttempt() { defaults.set(aiAttempts + 1, forKey: attemptsKey) }

    var sourceNote: String? { nil }

    // MARK: Refinement

    func refine(lookID: UUID, action: RefineAction) async {
        guard let current = edit, let look = current.looks.first(where: { $0.id == lookID }), !refining.contains(lookID) else { return }
        refining.insert(lookID)
        defer { refining.remove(lookID) }

        let wardrobe = items
        let others = current.looks.filter { $0.id != lookID }
        let history = personalization(wardrobe)
        let keep: Set<UUID>
        let replaced: [UUID]
        switch action {
        case .replace(let role):
            keep = Set(look.pieces.filter { $0.role != role }.map(\.itemID))
            replaced = look.pieces.filter { $0.role == role }.map(\.itemID)
        case .keep(let ids):
            keep = ids
            replaced = look.itemIDs.filter { !ids.contains($0) }
        default:
            keep = []
            replaced = []
        }
        if !replaced.isEmpty {
            record(.replaced, look: look, itemIDs: replaced)
        }

        var next: DailyLook?
        let refinement = GeminiGateway.DailyRefinement(
            intent: look.intent.rawValue,
            instruction: action.instruction,
            current: look.pieces.map { .init(itemId: $0.itemID.uuidString, role: $0.role.rawValue) },
            keepIDs: keep.map(\.uuidString),
            avoidIDs: replaced.map(\.uuidString),
            otherLookIDs: others.flatMap(\.itemIDs).map(\.uuidString)
        )
        if let envelope = await GeminiGateway.dailyLooks(
            items: wardrobe,
            occasion: current.occasion,
            weather: current.weather,
            profile: profile.profile,
            history: history,
            intents: [look.intent],
            refinement: refinement
        ) {
            next = stylist.validate(
                envelope.outfits, intents: [look.intent], items: wardrobe, occasion: current.occasion,
                weather: current.weather, keep: keep, avoid: Set(replaced)
            ).first { candidate in
                candidate.signature != look.signature && !others.contains { $0.signature == candidate.signature }
            }
        }
        if next == nil {
            next = stylist.refineLocally(
                look, action: action, items: wardrobe, occasion: current.occasion, weather: current.weather,
                profile: profile.profile, history: history, others: others, seed: stylist.dayIndex() + Int.random(in: 1...40)
            )
        }
        guard var refined = next else {
            notice = "No other combination in the closet fits that change."
            return
        }
        refined.intent = look.intent
        guard var latest = edit, latest.day == current.day, latest.occasion == current.occasion,
              let index = latest.looks.firstIndex(where: { $0.id == lookID }) else { return }
        latest.looks[index] = refined
        edit = latest
        notice = nil
        try? repository.save(latest)
    }

    // MARK: Feedback

    func setFeedback(_ value: LookFeedback, lookID: UUID) {
        update(lookID) { look in
            let next: LookFeedback? = look.feedback == value ? nil : value
            try? repository.removeSignals(ownerKey: ownerKey, lookID: lookID, kinds: [.liked, .disliked])
            if let next { record(next == .liked ? .liked : .disliked, look: look, itemIDs: look.itemIDs) }
            look.feedback = next
        }
    }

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

    private func update(_ lookID: UUID, _ change: (inout DailyLook) -> Void) {
        guard var current = edit, let index = current.looks.firstIndex(where: { $0.id == lookID }) else { return }
        change(&current.looks[index])
        edit = current
        try? repository.save(current)
    }

    private func record(_ kind: FeedbackKind, look: DailyLook, itemIDs: [UUID]) {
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

    // MARK: Wardrobe changes

    /// Called after archive, delete, or edit. Repairs affected looks locally instead of re-calling Gemini.
    func reconcileWardrobe() {
        guard let current = edit else { return }
        let wardrobe = items
        guard current.wardrobeVersion != DailyKey.wardrobeVersion(wardrobe) else { return }
        guard let repaired = stylist.repair(current, items: wardrobe, profile: profile.profile, history: personalization(wardrobe)) else { return }
        edit = repaired.looks.isEmpty ? nil : repaired
        try? repository.save(repaired)
    }

    func resetForSessionChange() {
        edit = nil
        notice = nil
        userID = nil
    }

    // MARK: Helpers

    private var resolvedUserID: String { userID ?? ownerKey }

    private func personalization(_ wardrobe: [ClothingItem]) -> PersonalizationPayload {
        stylist.personalization(
            items: wardrobe,
            outfits: outfits.visible(to: session, closet: closet.items),
            wearEvents: outfits.wearEvents,
            signals: (try? repository.signals(ownerKey: ownerKey, limit: 120)) ?? [],
            profile: profile.profile
        )
    }

    private static func storedOccasion(_ defaults: UserDefaults) -> Occasion? {
        guard let stored = defaults.string(forKey: Keys.occasion) else { return nil }
        let parts = stored.split(separator: "|").map(String.init)
        guard parts.count == 2, parts[0] == DailyKey.day() else { return nil }
        return Occasion(rawValue: parts[1])
    }

    private enum Keys {
        static let occasion = "rotation.daily.occasion"
    }
}
