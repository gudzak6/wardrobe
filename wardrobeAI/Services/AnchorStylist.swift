import Foundation

/// Validation and on-device fallback for AI Stylist looks built around one selected garment.
struct AnchorStylist {
    let base = DeterministicStylist()
    let daily = DailyStylist()

    // MARK: Validation

    /// Keeps only looks that use real, active wardrobe ids and include the selected garment.
    func validate(
        _ payloads: [GeminiGateway.AnchorPayload],
        anchorID: UUID,
        items: [ClothingItem],
        preference: StylePreference,
        ranks: [AnchorLookRank] = AnchorLookRank.allCases,
        keep: Set<UUID> = [],
        avoid: Set<UUID> = []
    ) -> [AnchorLook] {
        let active = items.filter { $0.status == .active }
        let byID = Dictionary(uniqueKeysWithValues: active.map { ($0.id, $0) })
        guard byID[anchorID] != nil else { return [] }
        let roles = Set(active.map(\.role))
        let limits: [ClothingRole: Int] = [.outerwear: 1, .top: 2, .bottom: 1, .footwear: 1, .accessory: 2]
        let required = keep.union([anchorID])
        var looks: [AnchorLook] = []
        var signatures: Set<[String]> = []
        var remaining = ranks

        for payload in payloads {
            guard !remaining.isEmpty else { break }
            var pieces: [OutfitPieceRef] = []
            var pairings: [UUID: String] = [:]
            var counts: [ClothingRole: Int] = [:]
            for piece in payload.pieces {
                guard let id = UUID(uuidString: piece.itemId), let item = byID[id],
                      !avoid.contains(id) || required.contains(id),
                      !pieces.contains(where: { $0.itemID == id }) else { continue }
                guard counts[item.role, default: 0] < limits[item.role, default: 1] else { continue }
                counts[item.role, default: 0] += 1
                pieces.append(OutfitPieceRef(id: UUID(), itemID: id, role: item.role, order: 0, isLocked: id == anchorID, itemName: item.name))
                if let note = clean(piece.pairing) { pairings[id] = note }
            }
            guard required.allSatisfy({ id in pieces.contains { $0.itemID == id } }) else { continue }
            if roles.contains(.top), !pieces.contains(where: { $0.role == .top }) { continue }
            if roles.contains(.bottom), !pieces.contains(where: { $0.role == .bottom }) { continue }
            pieces = ordered(pieces)
            let signature = pieces.map { "\($0.role.rawValue):\($0.itemID.uuidString)" }.sorted()
            guard !signatures.contains(signature) else { continue }
            signatures.insert(signature)

            let requested = AnchorLookRank(rawValue: payload.rank ?? "")
            let rank = requested.flatMap { remaining.contains($0) ? $0 : nil } ?? remaining[0]
            remaining.removeAll { $0 == rank }

            let resolved = pieces.compactMap { byID[$0.itemID] }
            let fallback = base.labeled(draft(pieces, occasion: preference.occasion ?? .everyday), items: active)
            looks.append(AnchorLook(
                id: UUID(),
                rank: rank,
                name: clean(payload.name) ?? fallback.name,
                occasion: Occasion.parse(payload.occasion) ?? preference.occasion ?? .everyday,
                style: clean(payload.style) ?? "",
                styleTags: (payload.styleTags ?? []).compactMap(clean).map { $0.lowercased() }.prefix(3).map { $0 },
                pieces: pieces,
                pairings: pairings,
                explanation: clean(payload.whyItWorks) ?? fallback.explanation,
                palette: (payload.palette ?? []).compactMap(clean).prefix(4).map { $0 }.nonEmpty ?? palette(resolved),
                layering: clean(payload.layering),
                tips: (payload.tips ?? []).compactMap(clean).prefix(2).map { $0 },
                missingCategories: missing(pieces, items: active, extra: payload.missingCategories ?? []),
                source: .gemini
            ))
        }
        return looks.sorted { rankIndex($0.rank) < rankIndex($1.rank) }
    }

    func analysis(_ payload: GeminiGateway.AnchorAnalysisPayload?) -> AnchorAnalysis? {
        guard let payload, let summary = clean(payload.summary) else { return nil }
        return AnchorAnalysis(
            summary: summary,
            isStatement: payload.statement?.lowercased() == "statement",
            colorStrategy: clean(payload.colorStrategy),
            aesthetic: (payload.aesthetic ?? []).compactMap(clean).map { $0.lowercased() }.prefix(3).map { $0 }
        )
    }

    // MARK: On-device fallback

    /// Rule-based looks around the selected garment. These are never presented as AI recommendations.
    func localLooks(
        anchorID: UUID,
        items: [ClothingItem],
        preference: StylePreference,
        weather: WeatherContext,
        profile: UserProfile,
        history: PersonalizationPayload,
        avoiding previous: [[String]] = [],
        seed: Int
    ) -> [AnchorLook] {
        let active = items.filter { $0.status == .active }
        guard let anchor = active.first(where: { $0.id == anchorID }), base.readiness(for: active).canDress else { return [] }
        let occasion = preference.occasion ?? defaultOccasion(for: anchor)
        var signatures = Set(previous)
        var looks: [AnchorLook] = []

        for (offset, rank) in AnchorLookRank.allCases.enumerated() {
            var ask = daily.request(occasion: occasion, weather: weather, profile: profile)
            ask.requiredIDs = [anchorID]
            switch rank {
            case .bestMatch: break
            case .alternative: ask.occasion = preference == .casual ? occasion : daily.elevated(occasion)
            case .creative:
                ask.occasion = preference == .aiDecides ? daily.casual(occasion) : occasion
                ask.preferredColors = []
            }
            let usedSupport = Set(looks.flatMap { $0.pieces.filter { $0.itemID != anchorID && ($0.role == .top || $0.role == .bottom) }.map(\.itemID) })
            var choice: OutfitDraft?
            for attempt in 0..<6 {
                var tryAsk = ask
                if attempt < 3 { tryAsk.excludedIDs = usedSupport }
                let drafts = base.outfits(items: active, request: tryAsk, anchors: [anchor], step: seed + offset * 5 + attempt)
                choice = drafts.first { draft in
                    draft.pieces.contains { $0.itemID == anchorID } && !signatures.contains(draft.signature)
                }
                if choice != nil { break }
            }
            guard let draft = choice else { continue }
            signatures.insert(draft.signature)
            looks.append(look(from: draft, rank: rank, anchorID: anchorID, occasion: ask.occasion ?? occasion, items: active))
        }
        return looks
    }

    /// Applies a quick refinement on device. Returns nil when no different valid look exists.
    func refineLocally(
        _ look: AnchorLook,
        action: AnchorRefineAction,
        anchorID: UUID,
        items: [ClothingItem],
        weather: WeatherContext,
        profile: UserProfile,
        others: [AnchorLook],
        seed: Int
    ) -> AnchorLook? {
        let active = items.filter { $0.status == .active }
        let byID = Dictionary(uniqueKeysWithValues: active.map { ($0.id, $0) })
        let otherIDs = Set(others.flatMap(\.itemIDs)).subtracting([anchorID])
        var ask = daily.request(occasion: look.occasion, weather: weather, profile: profile)
        ask.requiredIDs = [anchorID]
        ask.lockedIDs = [anchorID]
        var draft = look.draft
        for index in draft.pieces.indices { draft.pieces[index].isLocked = draft.pieces[index].itemID == anchorID }
        let anchor = byID[anchorID]

        switch action {
        case .replace(let role):
            let current = Set(look.itemIDs)
            guard let replacement = base.pick(role: role, from: active, request: ask, anchor: anchor, step: seed, excluding: current.union(otherIDs))
                ?? base.pick(role: role, from: active, request: ask, anchor: anchor, step: seed, excluding: current) else { return nil }
            if let index = draft.pieces.firstIndex(where: { $0.role == role && $0.itemID != anchorID }) {
                draft.pieces[index].itemID = replacement.id
                draft.pieces[index].itemName = replacement.name
            } else if role == .outerwear || role == .accessory {
                draft.pieces.insert(OutfitPieceRef(id: UUID(), itemID: replacement.id, role: role, order: 0, isLocked: false, itemName: replacement.name), at: 0)
            } else {
                return nil
            }
        case .moreCasual, .moreElevated:
            ask.occasion = action == .moreCasual ? daily.casual(look.occasion) : daily.elevated(look.occasion)
            draft = base.regenerate(draft, items: active, request: ask, step: seed)
        case .warmer:
            ask.temperature = weather.band.warmer
            ask.layering = .standard
            if !draft.pieces.contains(where: { $0.role == .outerwear }),
               let layer = base.pick(role: .outerwear, from: active, request: ask, anchor: anchor, step: seed, excluding: Set(look.itemIDs)) {
                draft.pieces.insert(OutfitPieceRef(id: UUID(), itemID: layer.id, role: .outerwear, order: 0, isLocked: false, itemName: layer.name), at: 0)
            } else {
                draft = base.regenerate(draft, items: active, request: ask, step: seed)
            }
        case .lessLayering:
            let before = draft.pieces.count
            draft.pieces.removeAll { $0.itemID != anchorID && $0.role == .outerwear }
            let tops = draft.pieces.filter { $0.role == .top }
            if tops.count > 1, let extra = tops.first(where: { $0.itemID != anchorID }) {
                draft.pieces.removeAll { $0.id == extra.id }
            }
            if draft.pieces.count == before { return nil }
        case .differentColors:
            let colors = Set(look.pieces.filter { $0.itemID != anchorID }.compactMap { byID[$0.itemID]?.primaryColor?.lowercased() })
            for role in Set(look.pieces.map(\.role)) {
                let sameColor = active.filter { $0.role == role && $0.id != anchorID && colors.contains($0.primaryColor?.lowercased() ?? "") }.map(\.id)
                if active.contains(where: { $0.role == role && !sameColor.contains($0.id) && $0.id != anchorID }) {
                    ask.excludedIDs.formUnion(sameColor)
                }
            }
            draft = base.regenerate(draft, items: active, request: ask, step: seed)
        case .custom:
            draft = base.regenerate(draft, items: active, request: ask, step: seed)
        }

        guard draft.signature != look.signature,
              draft.pieces.contains(where: { $0.itemID == anchorID }),
              draft.pieces.contains(where: { $0.role == .top }),
              draft.pieces.contains(where: { $0.role == .bottom }) else { return nil }
        var next = self.look(from: draft, rank: look.rank, anchorID: anchorID, occasion: ask.occasion ?? look.occasion, items: active)
        next.isSaved = false
        next.wornAt = nil
        return next
    }

    func look(from draft: OutfitDraft, rank: AnchorLookRank, anchorID: UUID, occasion: Occasion, items: [ClothingItem]) -> AnchorLook {
        let labeled = base.labeled(draft, items: items)
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        var pieces = ordered(labeled.pieces)
        for index in pieces.indices { pieces[index].isLocked = pieces[index].itemID == anchorID }
        let resolved = pieces.compactMap { byID[$0.itemID] }
        return AnchorLook(
            id: UUID(),
            rank: rank,
            name: labeled.name,
            occasion: occasion,
            style: labeled.style,
            styleTags: Array(Set(resolved.flatMap(\.styleTags).map { $0.lowercased() })).sorted().prefix(3).map { $0 },
            pieces: pieces,
            pairings: [:],
            explanation: labeled.explanation,
            palette: palette(resolved),
            layering: labeled.layering,
            tips: [],
            missingCategories: missing(pieces, items: items, extra: []),
            source: .local
        )
    }

    // MARK: Helpers

    func defaultOccasion(for anchor: ClothingItem) -> Occasion {
        switch anchor.formality {
        case .some(let formality) where formality.rank >= Occasion.office.formality.rank: .smartCasual
        default: .everyday
        }
    }

    private func draft(_ pieces: [OutfitPieceRef], occasion: Occasion) -> OutfitDraft {
        OutfitDraft(id: UUID(), name: "", occasion: occasion, style: "", explanation: "", layering: nil,
                    adjustments: nil, pieces: pieces, missingCategories: [], isCurated: false)
    }

    private func rankIndex(_ rank: AnchorLookRank) -> Int {
        AnchorLookRank.allCases.firstIndex(of: rank) ?? 0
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

    private func palette(_ items: [ClothingItem]) -> [String] {
        var colors: [String] = []
        for color in items.compactMap(\.primaryColor) where !colors.contains(where: { $0.caseInsensitiveCompare(color) == .orderedSame }) {
            colors.append(color.capitalized)
        }
        return Array(colors.prefix(4))
    }

    private func missing(_ pieces: [OutfitPieceRef], items: [ClothingItem], extra: [String]) -> [ClothingCategory] {
        var missing: [ClothingCategory] = []
        let roles = Set(pieces.map(\.role))
        if !roles.contains(.footwear) && !items.contains(where: { $0.category == .shoes }) {
            missing.append(.shoes)
        }
        for value in extra {
            guard let category = category(value), !missing.contains(category), category != .accessories,
                  !items.contains(where: { $0.category == category }) else { continue }
            missing.append(category)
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
