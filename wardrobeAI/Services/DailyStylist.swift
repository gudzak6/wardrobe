import Foundation

/// Daily-edit logic layered on the deterministic stylist: personalization context, validation of
/// model output, intent-specific local fallbacks, refinement, and repair after closet changes.
struct DailyStylist {
    let base = DeterministicStylist()

    // MARK: Personalization

    func personalization(
        items: [ClothingItem],
        outfits: [Outfit],
        wearEvents: [WearEvent],
        signals: [StyleSignal],
        profile: UserProfile,
        now: Date = .now
    ) -> PersonalizationPayload {
        let active = items.filter { $0.status == .active }
        let byID = Dictionary(uniqueKeysWithValues: active.map { ($0.id, $0) })
        let known = Set(byID.keys)
        func summary(_ name: String, _ ids: [UUID]) -> PersonalizationPayload.LookSummary? {
            let kept = ids.filter(known.contains)
            guard kept.count >= 2 else { return nil }
            return .init(name: name, itemIds: kept.map(\.uuidString))
        }

        var payload = PersonalizationPayload()
        payload.liked = signals.filter { $0.kind == .liked }.prefix(8).compactMap { summary($0.lookName, $0.itemIDs) }
        payload.disliked = signals.filter { $0.kind == .disliked }.prefix(8).compactMap { summary($0.lookName, $0.itemIDs) }

        let visibleOutfits = outfits.filter { outfit in outfit.pieces.allSatisfy { known.contains($0.itemID) } }
        payload.favorites = visibleOutfits.filter(\.isFavorite).prefix(6).compactMap { summary($0.name, $0.pieces.map(\.itemID)) }
        payload.saved = visibleOutfits.sorted { $0.updatedAt > $1.updatedAt }.prefix(8).compactMap { summary($0.name, $0.pieces.map(\.itemID)) }

        let outfitByID = Dictionary(uniqueKeysWithValues: outfits.map { ($0.id, $0) })
        let calendar = Calendar.current
        payload.recentlyWorn = wearEvents
            .filter { now.timeIntervalSince($0.wornOn) < 14 * 86_400 }
            .sorted { $0.wornOn > $1.wornOn }
            .prefix(10)
            .compactMap { event in
                guard let outfit = outfitByID[event.outfitID] else { return nil }
                let ids = outfit.pieces.map(\.itemID).filter(known.contains)
                guard !ids.isEmpty else { return nil }
                let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: event.wornOn), to: calendar.startOfDay(for: now)).day ?? 0
                return .init(daysAgo: max(0, days), itemIds: ids.map(\.uuidString))
            }

        var replaced: [String] = []
        for signal in signals where signal.kind == .replaced {
            for id in signal.itemIDs where known.contains(id) && !replaced.contains(id.uuidString) {
                replaced.append(id.uuidString)
            }
        }
        payload.replacedItemIds = Array(replaced.prefix(12))

        var colorCounts: [String: Int] = [:]
        var styleCounts: [String: Int] = [:]
        func tally(_ ids: [UUID], weight: Int) {
            for id in ids {
                guard let item = byID[id] else { continue }
                if let color = item.primaryColor?.lowercased() { colorCounts[color, default: 0] += weight }
                for tag in item.styleTags { styleCounts[tag.lowercased(), default: 0] += weight }
            }
        }
        for signal in signals {
            switch signal.kind {
            case .liked: tally(signal.itemIDs, weight: 3)
            case .saved, .worn: tally(signal.itemIDs, weight: 2)
            case .disliked, .replaced: break
            }
        }
        for outfit in visibleOutfits { tally(outfit.pieces.map(\.itemID), weight: outfit.isFavorite ? 2 : 1) }
        payload.frequentColors = colorCounts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.prefix(5).map(\.key)
        let counted = styleCounts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.prefix(5).map(\.key)
        for style in profile.aesthetics.map({ $0.lowercased() }) + counted where !payload.preferredStyles.contains(style) {
            payload.preferredStyles.append(style)
        }

        // A bulk import gives every piece the same age, so "recent" means newer than the wardrobe's median.
        let dates = active.map(\.createdAt).sorted()
        if let median = dates.isEmpty ? nil : dates[dates.count / 2] {
            payload.recentlyAddedIds = active
                .filter { $0.createdAt > median.addingTimeInterval(86_400) && now.timeIntervalSince($0.createdAt) < 30 * 86_400 }
                .sorted { $0.createdAt > $1.createdAt }
                .prefix(8)
                .map(\.id.uuidString)
        }

        let wornRecently = Set(payload.recentlyWorn.flatMap(\.itemIds))
        let candidates = active.filter { !wornRecently.contains($0.id.uuidString) && ($0.role == .top || $0.role == .bottom || $0.role == .outerwear) }
        let lowest = candidates.map(\.wearCount).min() ?? 0
        let underused = candidates.filter { $0.wearCount <= lowest + 1 }.sorted { $0.id.uuidString < $1.id.uuidString }
        if underused.count > 12 {
            let offset = dayIndex(now) % underused.count
            payload.underusedIds = (Array(underused[offset...]) + Array(underused[..<offset])).prefix(12).map(\.id.uuidString)
        } else {
            payload.underusedIds = underused.map(\.id.uuidString)
        }
        return payload
    }

    // MARK: Requests

    func request(occasion: Occasion, weather: WeatherContext, profile: UserProfile) -> StylingRequest {
        var request = StylingRequest()
        request.occasion = occasion
        request.aesthetics = profile.aesthetics
        request.preferredColors = profile.preferredColors
        request.season = weather.season
        request.temperature = weather.band
        request.layering = weather.band.isWarm ? .none : .standard
        return request
    }

    func elevated(_ occasion: Occasion) -> Occasion {
        switch occasion {
        case .everyday, .weekend, .travel: .smartCasual
        case .smartCasual: .office
        case .office: .dinner
        case .dinner, .dateNight, .goingOut: .dinner
        case .formal: .formal
        }
    }

    func casual(_ occasion: Occasion) -> Occasion {
        switch occasion {
        case .formal: .dinner
        case .dinner, .dateNight, .goingOut: .smartCasual
        case .office: .smartCasual
        case .smartCasual, .everyday, .weekend, .travel: .weekend
        }
    }

    // MARK: Local looks

    func localLooks(
        items: [ClothingItem],
        occasion: Occasion,
        weather: WeatherContext,
        profile: UserProfile,
        history: PersonalizationPayload,
        intents: [StylingIntent],
        existing: [DailyLook] = [],
        seed: Int
    ) -> [DailyLook] {
        let active = items.filter { $0.status == .active }
        guard base.readiness(for: active).canDress else { return [] }
        var looks: [DailyLook] = []
        var signatures = Set(existing.map(\.signature))
        signatures.formUnion(history.recentlyWorn.filter { $0.daysAgo <= 3 }.map { $0.itemIds.sorted() }.map { ids in
            active.filter { ids.contains($0.id.uuidString) }.map { "\($0.role.rawValue):\($0.id.uuidString)" }.sorted()
        })
        let disliked = Set(history.disliked.map { $0.itemIds.sorted() })

        for intent in intents {
            let prior = existing + looks
            let usedPrimary = Set(prior.flatMap { $0.pieces.filter { $0.role == .top || $0.role == .bottom }.map(\.itemID) })
            var ask = request(occasion: occasion, weather: weather, profile: profile)
            var anchors: [ClothingItem] = []
            let step = seed + (StylingIntent.allCases.firstIndex(of: intent) ?? 0)
            switch intent {
            case .reliable:
                break
            case .elevated:
                ask.occasion = elevated(occasion)
                if !weather.band.isWarm { ask.layering = .standard }
            case .discovery:
                if let anchor = discoveryAnchor(active, occasion: occasion, weather: weather, history: history, avoiding: usedPrimary, seed: seed) {
                    anchors = [anchor]
                }
            }

            var choice: OutfitDraft?
            for attempt in 0..<4 {
                var tryAsk = ask
                if attempt < 2 { tryAsk.excludedIDs.formUnion(usedPrimary) }
                let drafts = base.outfits(items: active, request: tryAsk, anchors: attempt == 3 ? [] : anchors, step: step + attempt)
                choice = drafts.first { draft in
                    !signatures.contains(draft.signature) && !disliked.contains(draft.pieces.map(\.itemID.uuidString).sorted())
                }
                if choice != nil { break }
            }
            guard var draft = choice else { continue }
            draft.occasion = occasion
            signatures.insert(draft.signature)
            looks.append(look(from: draft, intent: intent, occasion: occasion, weather: weather, items: active))
        }
        return looks
    }

    private func discoveryAnchor(
        _ active: [ClothingItem],
        occasion: Occasion,
        weather: WeatherContext,
        history: PersonalizationPayload,
        avoiding: Set<UUID>,
        seed: Int
    ) -> ClothingItem? {
        let target = occasion.formality.rank
        let preferred = Set(history.recentlyAddedIds + history.underusedIds)
        let pool = active.filter { item in
            (item.role == .top || item.role == .bottom)
                && !avoiding.contains(item.id)
                && preferred.contains(item.id.uuidString)
                && abs((item.formality?.rank ?? target) - target) <= 1
                && !(weather.band.isWarm && item.warmth == .heavy)
                && !(weather.band == .cold && item.warmth == .light && item.role == .top && item.subcategory == .tShirt)
        }
        guard !pool.isEmpty else { return nil }
        let recent = pool.filter { history.recentlyAddedIds.contains($0.id.uuidString) }
        let source = recent.isEmpty ? pool.sorted { $0.id.uuidString < $1.id.uuidString } : recent
        return source[abs(seed) % source.count]
    }

    func look(from draft: OutfitDraft, intent: StylingIntent, occasion: Occasion, weather: WeatherContext, items: [ClothingItem]) -> DailyLook {
        let labeled = base.labeled(draft, items: items)
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        let pieces = ordered(labeled.pieces)
        let resolved = pieces.compactMap { byID[$0.itemID] }
        return DailyLook(
            id: UUID(),
            intent: intent,
            name: labeled.name,
            occasion: occasion,
            styleTags: Array(Set(resolved.flatMap(\.styleTags).map { $0.lowercased() })).sorted().prefix(3).map { $0 },
            pieces: pieces,
            explanation: labeled.explanation,
            palette: palette(for: resolved),
            layering: labeled.layering,
            weatherNote: weatherNote(for: resolved, weather: weather),
            missingCategories: missing(for: pieces, items: items, extra: []),
            source: .local
        )
    }

    // MARK: Validation

    func validate(
        _ payloads: [GeminiGateway.DailyPayload],
        intents: [StylingIntent],
        items: [ClothingItem],
        occasion: Occasion,
        weather: WeatherContext,
        keep: Set<UUID> = [],
        avoid: Set<UUID> = []
    ) -> [DailyLook] {
        let active = items.filter { $0.status == .active }
        let byID = Dictionary(uniqueKeysWithValues: active.map { ($0.id, $0) })
        let roles = Set(active.map(\.role))
        let limits: [ClothingRole: Int] = [.outerwear: 1, .top: 2, .bottom: 1, .footwear: 1, .accessory: 2]
        var looks: [DailyLook] = []
        var signatures: Set<[String]> = []
        var remaining = intents

        for payload in payloads {
            guard !remaining.isEmpty else { break }
            var pieces: [OutfitPieceRef] = []
            var counts: [ClothingRole: Int] = [:]
            for piece in payload.pieces {
                guard let id = UUID(uuidString: piece.itemId), let item = byID[id], !avoid.contains(id) || keep.contains(id),
                      !pieces.contains(where: { $0.itemID == id }) else { continue }
                let role = item.role
                guard counts[role, default: 0] < limits[role, default: 1] else { continue }
                counts[role, default: 0] += 1
                pieces.append(OutfitPieceRef(id: UUID(), itemID: id, role: role, order: 0, isLocked: keep.contains(id), itemName: item.name))
            }
            for id in keep where !pieces.contains(where: { $0.itemID == id }) {
                guard let item = byID[id] else { continue }
                pieces.append(OutfitPieceRef(id: UUID(), itemID: id, role: item.role, order: 0, isLocked: true, itemName: item.name))
            }
            if roles.contains(.top), !pieces.contains(where: { $0.role == .top }) { continue }
            if roles.contains(.bottom), !pieces.contains(where: { $0.role == .bottom }) { continue }
            pieces = ordered(pieces)
            let signature = pieces.map { "\($0.role.rawValue):\($0.itemID.uuidString)" }.sorted()
            guard !signatures.contains(signature) else { continue }

            let requested = StylingIntent(rawValue: payload.intent?.lowercased() ?? "")
            let intent = requested.flatMap { remaining.contains($0) ? $0 : nil } ?? remaining[0]
            remaining.removeAll { $0 == intent }
            signatures.insert(signature)

            let resolved = pieces.compactMap { byID[$0.itemID] }
            let fallback = base.labeled(OutfitDraft(
                id: UUID(), name: "", occasion: occasion, style: "", explanation: "", layering: nil,
                adjustments: nil, pieces: pieces, missingCategories: [], isCurated: false
            ), items: active)
            let extra = (payload.missingCategories ?? []).compactMap(category)
            looks.append(DailyLook(
                id: UUID(),
                intent: intent,
                name: clean(payload.name) ?? fallback.name,
                occasion: Occasion.parse(payload.occasion) ?? occasion,
                styleTags: (payload.styleTags ?? []).compactMap(clean).map { $0.lowercased() }.prefix(3).map { $0 },
                pieces: pieces,
                explanation: clean(payload.explanation) ?? fallback.explanation,
                palette: (payload.palette ?? []).compactMap(clean).prefix(4).map { $0 }.nonEmpty ?? palette(for: resolved),
                layering: clean(payload.layering),
                weatherNote: clean(payload.weatherSuitability) ?? weatherNote(for: resolved, weather: weather),
                missingCategories: missing(for: pieces, items: active, extra: extra),
                source: .gemini
            ))
        }
        return looks
    }

    /// Swaps a primary piece out of the discovery look when the same piece anchors all three looks.
    func diversify(_ looks: [DailyLook], items: [ClothingItem], request: StylingRequest) -> [DailyLook] {
        guard looks.count >= 3 else { return looks }
        let active = items.filter { $0.status == .active }
        var result = looks
        for role in [ClothingRole.top, .bottom, .outerwear] {
            let shared = looks.dropFirst().reduce(Set(looks[0].pieces.filter { $0.role == role }.map(\.itemID))) { common, look in
                common.intersection(look.pieces.filter { $0.role == role }.map(\.itemID))
            }
            guard let repeated = shared.first, active.filter({ $0.role == role }).count > 1,
                  let index = result.lastIndex(where: { $0.intent == .discovery }) ?? result.indices.last,
                  let pieceIndex = result[index].pieces.firstIndex(where: { $0.itemID == repeated }),
                  !result[index].pieces[pieceIndex].isLocked else { continue }
            let used = Set(result[index].pieces.map(\.itemID))
            let anchor = active.first { item in result[index].pieces.contains { $0.itemID == item.id && $0.role != role } }
            guard let replacement = base.pick(role: role, from: active, request: request, anchor: anchor, step: 0, excluding: used) else { continue }
            result[index].pieces[pieceIndex].itemID = replacement.id
            result[index].pieces[pieceIndex].itemName = replacement.name
            result[index] = relabel(result[index], items: active, keepCopy: false)
        }
        return result
    }

    // MARK: Refinement

    func refineLocally(
        _ look: DailyLook,
        action: RefineAction,
        items: [ClothingItem],
        occasion: Occasion,
        weather: WeatherContext,
        profile: UserProfile,
        history: PersonalizationPayload,
        others: [DailyLook],
        seed: Int
    ) -> DailyLook? {
        let active = items.filter { $0.status == .active }
        let byID = Dictionary(uniqueKeysWithValues: active.map { ($0.id, $0) })
        let otherIDs = Set(others.flatMap(\.itemIDs))
        var ask = request(occasion: occasion, weather: weather, profile: profile)
        var draft = look.draft

        switch action {
        case .fresh:
            return localLooks(
                items: active, occasion: occasion, weather: weather, profile: profile, history: history,
                intents: [look.intent], existing: others + [look], seed: seed + 7
            ).first
        case .replace(let role):
            let anchor = look.pieces.first { $0.role != role }.flatMap { byID[$0.itemID] }
            let current = Set(look.itemIDs)
            let replacement = base.pick(role: role, from: active, request: ask, anchor: anchor, step: seed, excluding: current.union(otherIDs))
                ?? base.pick(role: role, from: active, request: ask, anchor: anchor, step: seed, excluding: current)
            guard let replacement else { return nil }
            if let index = draft.pieces.firstIndex(where: { $0.role == role }) {
                draft.pieces[index].itemID = replacement.id
                draft.pieces[index].itemName = replacement.name
            } else {
                draft.pieces.insert(OutfitPieceRef(id: UUID(), itemID: replacement.id, role: role, order: 0, isLocked: false, itemName: replacement.name), at: 0)
            }
        case .keep(let ids):
            ask.lockedIDs = ids
            ask.excludedIDs = otherIDs.subtracting(ids)
            draft = base.regenerate(draft, items: active, request: ask, step: seed)
        case .moreCasual, .moreElevated:
            ask.occasion = action == .moreCasual ? casual(occasion) : elevated(occasion)
            if action == .moreCasual { ask.layering = weather.band.wantsLayer ? .light : .none }
            draft = base.regenerate(draft, items: active, request: ask, step: seed)
            if action == .moreCasual, !weather.band.wantsLayer {
                draft.pieces.removeAll { $0.role == .outerwear }
            }
        case .warmer:
            ask.temperature = weather.band.warmer
            ask.layering = .standard
            for piece in draft.pieces where piece.role == .bottom { ask.lockedIDs.insert(piece.itemID) }
            draft = base.regenerate(draft, items: active, request: ask, step: seed)
            if !draft.pieces.contains(where: { $0.role == .outerwear }),
               let layer = base.pick(role: .outerwear, from: active, request: ask, anchor: byID[draft.pieces.first { $0.role == .top }?.itemID ?? UUID()], step: seed, excluding: otherIDs) {
                draft.pieces.insert(OutfitPieceRef(id: UUID(), itemID: layer.id, role: .outerwear, order: 0, isLocked: false, itemName: layer.name), at: 0)
            }
        case .lighter:
            ask.temperature = weather.band.lighter
            ask.layering = .none
            draft.pieces.removeAll { $0.role == .outerwear }
            for piece in draft.pieces where piece.role == .bottom { ask.lockedIDs.insert(piece.itemID) }
            if let top = draft.pieces.first(where: { $0.role == .top }), let item = byID[top.itemID], item.warmth == .heavy || item.warmth == .warm {
                draft = base.regenerate(draft, items: active, request: ask, step: seed)
            }
        case .differentColors:
            let colors = Set(look.pieces.compactMap { byID[$0.itemID]?.primaryColor?.lowercased() })
            for role in Set(look.pieces.map(\.role)) {
                let sameColor = active.filter { $0.role == role && colors.contains($0.primaryColor?.lowercased() ?? "") }.map(\.id)
                let others = active.filter { $0.role == role && !sameColor.contains($0.id) }
                if !others.isEmpty { ask.excludedIDs.formUnion(sameColor) }
            }
            draft = base.regenerate(draft, items: active, request: ask, step: seed)
        }

        guard draft.signature != look.signature,
              draft.pieces.contains(where: { $0.role == .top }),
              draft.pieces.contains(where: { $0.role == .bottom }) else { return nil }
        var next = look
        next.pieces = ordered(draft.pieces)
        next = relabel(next, items: active, keepCopy: false)
        next.id = UUID()
        next.source = .local
        next.feedback = nil
        next.isSaved = false
        next.wornAt = nil
        next.weatherNote = weatherNote(for: next.pieces.compactMap { byID[$0.itemID] }, weather: weather)
        return next
    }

    // MARK: Repair

    /// Replaces pieces that were archived, deleted, or recategorized. Returns nil when nothing changed.
    func repair(_ edit: DailyRecommendations, items: [ClothingItem], profile: UserProfile, history: PersonalizationPayload) -> DailyRecommendations? {
        let active = items.filter { $0.status == .active }
        let byID = Dictionary(uniqueKeysWithValues: active.map { ($0.id, $0) })
        var next = edit
        var changed = false
        let ask = request(occasion: edit.occasion, weather: edit.weather, profile: profile)
        for index in next.looks.indices {
            var look = next.looks[index]
            let broken = look.pieces.filter { piece in byID[piece.itemID].map { $0.role != piece.role } ?? true }
            guard !broken.isEmpty else { continue }
            changed = true
            look.pieces.removeAll { piece in broken.contains(where: { $0.id == piece.id }) }
            for piece in broken where piece.role == .top || piece.role == .bottom {
                let used = Set(look.itemIDs)
                let anchor = look.pieces.first.flatMap { byID[$0.itemID] }
                if let replacement = base.pick(role: piece.role, from: active, request: ask, anchor: anchor, step: index, excluding: used) {
                    look.pieces.append(OutfitPieceRef(id: UUID(), itemID: replacement.id, role: replacement.role, order: 0, isLocked: false, itemName: replacement.name))
                }
            }
            if look.pieces.contains(where: { $0.role == .top }) && look.pieces.contains(where: { $0.role == .bottom }) {
                look.pieces = ordered(look.pieces)
                look = relabel(look, items: active, keepCopy: false)
                look.source = .local
                next.looks[index] = look
            } else if let fresh = localLooks(
                items: active, occasion: edit.occasion, weather: edit.weather, profile: profile, history: history,
                intents: [look.intent], existing: next.looks.filter { $0.id != look.id }, seed: index + 11
            ).first {
                next.looks[index] = fresh
            } else {
                next.looks.remove(at: index)
                return next.looks.isEmpty ? next : repair(next, items: items, profile: profile, history: history) ?? next
            }
        }
        let version = DailyKey.wardrobeVersion(items)
        if next.wardrobeVersion != version {
            next.wardrobeVersion = version
            changed = true
        }
        return changed ? next : nil
    }

    // MARK: Helpers

    func dayIndex(_ date: Date = .now) -> Int {
        Int(Calendar.current.startOfDay(for: date).timeIntervalSince1970 / 86_400)
    }

    private func relabel(_ look: DailyLook, items: [ClothingItem], keepCopy: Bool) -> DailyLook {
        let labeled = base.labeled(look.draft, items: items)
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        var next = look
        next.pieces = ordered(labeled.pieces)
        if !keepCopy {
            next.name = labeled.name
            next.explanation = labeled.explanation
            next.layering = labeled.layering
        }
        next.palette = palette(for: next.pieces.compactMap { byID[$0.itemID] })
        next.missingCategories = missing(for: next.pieces, items: items, extra: [])
        return next
    }

    private func ordered(_ pieces: [OutfitPieceRef]) -> [OutfitPieceRef] {
        let rank: [ClothingRole: Int] = [.outerwear: 0, .top: 1, .bottom: 2, .footwear: 3, .accessory: 4]
        var sorted = pieces.enumerated().sorted { lhs, rhs in
            let left = rank[lhs.element.role] ?? 9
            let right = rank[rhs.element.role] ?? 9
            return left == right ? lhs.offset < rhs.offset : left < right
        }.map(\.element)
        for index in sorted.indices { sorted[index].order = index }
        return sorted
    }

    private func palette(for items: [ClothingItem]) -> [String] {
        var colors: [String] = []
        for color in items.compactMap(\.primaryColor) where !colors.contains(where: { $0.caseInsensitiveCompare(color) == .orderedSame }) {
            colors.append(color.capitalized)
        }
        return colors
    }

    private func weatherNote(for items: [ClothingItem], weather: WeatherContext) -> String? {
        let outer = items.first { $0.role == .outerwear }
        switch weather.band {
        case .cold, .cool:
            if let outer { return "The \(outer.name.lowercased()) handles a \(weather.band.rawValue) day." }
            return "Add a coat if you are outside for long; there is no outer layer here."
        case .mild:
            return outer.map { "The \($0.name.lowercased()) is easy to take off as the day warms." }
        case .warm, .hot:
            if let heavy = items.first(where: { $0.warmth == .heavy }) {
                return "The \(heavy.name.lowercased()) may run warm today."
            }
            return "No outer layer needed for a \(weather.band.rawValue) day."
        }
    }

    private func missing(for pieces: [OutfitPieceRef], items: [ClothingItem], extra: [ClothingCategory]) -> [ClothingCategory] {
        var missing: [ClothingCategory] = []
        let roles = Set(pieces.map(\.role))
        if !roles.contains(.footwear) && !items.contains(where: { $0.category == .shoes && $0.status == .active }) {
            missing.append(.shoes)
        }
        for category in extra where !missing.contains(category) && !roles.contains(category.role) && category != .accessories {
            if category == .shoes || !items.contains(where: { $0.category == category && $0.status == .active }) {
                missing.append(category)
            }
        }
        return missing
    }

    private func category(_ value: String) -> ClothingCategory? {
        switch value.lowercased() {
        case "shoes", "footwear": .shoes
        case "tops", "top": .tops
        case "bottoms", "bottom": .bottoms
        case "outerwear": .outerwear
        case "accessories", "accessory": .accessories
        default: nil
        }
    }

    private func clean(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty || trimmed.lowercased() == "null" { return nil }
        return trimmed
    }
}

private extension Array {
    var nonEmpty: [Element]? { isEmpty ? nil : self }
}
