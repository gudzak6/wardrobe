import Foundation

struct DeterministicStylist {
    private let neutralColors: Set<String> = [
        "black", "charcoal", "grey", "gray", "beige", "cream", "ivory", "white", "navy", "blue", "light blue", "taupe"
    ]

    func readiness(for items: [ClothingItem]) -> WardrobeReadiness {
        let active = items.filter { $0.status == .active }
        let categories = Set(active.map(\.category))
        let essentials = [ClothingCategory.tops, .bottoms].filter { !categories.contains($0) }
        return WardrobeReadiness(missingEssentials: essentials, missingShoes: !categories.contains(.shoes))
    }

    func dailyOutfits(items: [ClothingItem], request: StylingRequest = StylingRequest(), rotation: Int = 0) -> [OutfitDraft] {
        let curated = curatedOutfits(items: items, request: request, rotation: rotation)
        if !curated.isEmpty { return curated }
        guard let synthesized = synthesize(from: items, request: request, anchors: [], step: rotation) else { return [] }
        return [synthesized]
    }

    func outfits(
        items: [ClothingItem],
        request: StylingRequest,
        anchors: [ClothingItem],
        step: Int
    ) -> [OutfitDraft] {
        var ask = request
        if !anchors.isEmpty {
            ask.requiredIDs = Array(Set(ask.requiredIDs + anchors.map(\.id)))
        }
        let curated = curatedOutfits(items: items, request: ask, rotation: step)
        if !curated.isEmpty { return curated }
        guard let primary = synthesize(from: items, request: ask, anchors: anchors, step: step) else { return [] }
        var results = [primary]
        if let alternate = synthesize(from: items, request: ask, anchors: anchors, step: step + 1),
           alternate.signature != primary.signature {
            results.append(alternate)
        }
        return results
    }

    func labeled(_ draft: OutfitDraft, items: [ClothingItem]) -> OutfitDraft {
        describe(draft, items: items.filter { $0.status == .active }, curated: false)
    }

    func regenerate(_ draft: OutfitDraft, items: [ClothingItem], request: StylingRequest, step: Int) -> OutfitDraft {
        let active = items.filter { $0.status == .active }
        let byID = Dictionary(uniqueKeysWithValues: active.map { ($0.id, $0) })
        var next = draft
        var reserved = Set(draft.pieces.map(\.itemID))
        reserved.formUnion(request.excludedIDs)

        for index in next.pieces.indices {
            let piece = next.pieces[index]
            let locked = piece.isLocked || request.lockedIDs.contains(piece.itemID) || request.requiredIDs.contains(piece.itemID)
            if locked { continue }
            var poolExclusions = reserved
            poolExclusions.remove(piece.itemID)
            let anchor = byID[piece.itemID]
            guard let replacement = pick(
                role: piece.role,
                from: active,
                request: request,
                anchor: anchor,
                step: step + index,
                excluding: poolExclusions
            ) else { continue }
            reserved.remove(piece.itemID)
            reserved.insert(replacement.id)
            next.pieces[index].itemID = replacement.id
            next.pieces[index].itemName = replacement.name
        }

        return describe(next, items: active, curated: false)
    }

    func curatedOutfits(items: [ClothingItem], request: StylingRequest, rotation: Int) -> [OutfitDraft] {
        let active = items.filter { $0.status == .active }
        let known = Set(active.map(\.id))
        guard let catalog = try? DemoCatalog.load() else { return [] }

        let drafts = catalog.outfits.compactMap { outfit -> OutfitDraft? in
            if let occasion = request.occasion, outfit.occasion != occasion { return nil }
            let ids = outfit.pieces.map(\.itemID)
            guard ids.allSatisfy({ known.contains($0) && !request.excludedIDs.contains($0) }) else { return nil }
            guard request.requiredIDs.allSatisfy({ ids.contains($0) }) else { return nil }
            var draft = outfit.draft(named: active)
            if request.layering == .none || request.temperature?.isWarm == true {
                draft.pieces.removeAll { piece in
                    piece.role == .outerwear && !request.lockedIDs.contains(piece.itemID) && !request.requiredIDs.contains(piece.itemID)
                }
            }
            let roles = Set(draft.pieces.map(\.role))
            guard roles.contains(.top), roles.contains(.bottom) else { return nil }
            return describe(draft, items: active, curated: true)
        }

        guard !drafts.isEmpty else { return [] }
        let offset = ((rotation % drafts.count) + drafts.count) % drafts.count
        return Array(drafts[offset...]) + Array(drafts[..<offset])
    }

    private func synthesize(
        from items: [ClothingItem],
        request: StylingRequest,
        anchors: [ClothingItem],
        step: Int
    ) -> OutfitDraft? {
        let active = items.filter { $0.status == .active }
        guard readiness(for: active).canDress else { return nil }

        var pieces: [OutfitPieceRef] = []
        var used = request.excludedIDs

        for anchor in anchors where anchor.status == .active && !request.excludedIDs.contains(anchor.id) {
            pieces.append(piece(for: anchor, order: pieces.count, locked: request.lockedIDs.contains(anchor.id)))
            used.insert(anchor.id)
        }
        for required in request.requiredIDs {
            guard let item = active.first(where: { $0.id == required }), !used.contains(item.id) else { continue }
            pieces.append(piece(for: item, order: pieces.count, locked: true))
            used.insert(item.id)
        }

        let reference = anchors.first ?? active.first(where: { pieces.first?.itemID == $0.id })

        for role in [ClothingRole.top, .bottom] where !pieces.contains(where: { $0.role == role }) {
            guard let item = pick(role: role, from: active, request: request, anchor: reference, step: step, excluding: used) else {
                return nil
            }
            pieces.append(piece(for: item, order: pieces.count, locked: false))
            used.insert(item.id)
        }

        if shouldAddLayer(request: request, pieces: pieces), !pieces.contains(where: { $0.role == .outerwear }) {
            if let jacket = pick(role: .outerwear, from: active, request: request, anchor: reference, step: step, excluding: used) {
                pieces.insert(piece(for: jacket, order: 0, locked: false), at: 0)
                used.insert(jacket.id)
            }
        }

        if !pieces.contains(where: { $0.role == .footwear }),
           let shoes = pick(role: .footwear, from: active, request: request, anchor: reference, step: step, excluding: used) {
            pieces.append(piece(for: shoes, order: pieces.count, locked: false))
        }

        for index in pieces.indices {
            pieces[index].order = index
        }

        let draft = OutfitDraft(
            id: UUID(),
            name: "",
            occasion: request.occasion ?? .everyday,
            style: styleName(for: pieces, items: active),
            explanation: "",
            layering: nil,
            adjustments: nil,
            pieces: pieces,
            missingCategories: [],
            isCurated: false
        )
        return describe(draft, items: active, curated: false)
    }

    private func piece(for item: ClothingItem, order: Int, locked: Bool) -> OutfitPieceRef {
        OutfitPieceRef(
            id: UUID(),
            itemID: item.id,
            role: item.role,
            order: order,
            isLocked: locked,
            itemName: item.name
        )
    }

    private func shouldAddLayer(request: StylingRequest, pieces: [OutfitPieceRef]) -> Bool {
        if pieces.contains(where: { $0.role == .outerwear }) { return false }
        if request.layering == .none || request.temperature?.isWarm == true { return false }
        if request.layering == .light {
            return request.temperature == .cold || request.season == .winter
        }
        if request.temperature?.wantsLayer == true || request.season == .winter { return true }
        switch request.occasion {
        case .office, .dinner, .formal, .dateNight, .goingOut:
            return true
        default:
            return false
        }
    }

    func pick(
        role: ClothingRole,
        from items: [ClothingItem],
        request: StylingRequest,
        anchor: ClothingItem?,
        step: Int,
        excluding: Set<UUID>
    ) -> ClothingItem? {
        let pool = items.filter { item in
            item.status == .active && item.role == role && !excluding.contains(item.id) && !request.excludedIDs.contains(item.id)
        }
        let ranked = pool.sorted { lhs, rhs in
            let left = score(lhs, request: request, anchor: anchor)
            let right = score(rhs, request: request, anchor: anchor)
            if left == right { return lhs.name < rhs.name }
            return left > right
        }
        guard !ranked.isEmpty else { return nil }
        let window = Array(ranked.prefix(5))
        let index = abs(step) % window.count
        return window[index]
    }

    private func score(_ item: ClothingItem, request: StylingRequest, anchor: ClothingItem?) -> Int {
        var value = 0
        let tags = StyleVocabulary.tags(for: request.aesthetics)
        if !tags.isDisjoint(with: Set(item.styleTags.map { $0.lowercased() })) {
            value += 3
        }
        if let season = request.season, item.seasons.contains(season) {
            value += 3
        }
        if let color = item.primaryColor,
           request.preferredColors.contains(where: { $0.caseInsensitiveCompare(color) == .orderedSame }) {
            value += 3
        }
        if let target = request.occasion?.formality, let formality = item.formality {
            let gap = abs(formality.rank - target.rank)
            if gap == 0 { value += 4 }
            else if gap == 1 { value += 1 }
            else { value -= 4 }
        }
        if let anchor, let anchorFormality = anchor.formality, let formality = item.formality {
            let gap = abs(formality.rank - anchorFormality.rank)
            if gap >= 2 { value -= 3 }
        }
        if let color = item.primaryColor?.lowercased(), neutralColors.contains(color) {
            value += 1
        }
        if let anchor, let color = item.primaryColor,
           anchor.compatibleColors.contains(where: { $0.caseInsensitiveCompare(color) == .orderedSame })
            || item.compatibleColors.contains(where: { $0.caseInsensitiveCompare(anchor.primaryColor ?? "") == .orderedSame }) {
            value += 3
        }
        if request.temperature?.wantsLayer == true, item.warmth == .warm || item.warmth == .heavy {
            value += 2
        }
        if request.temperature?.isWarm == true, item.warmth == .light {
            value += 2
        }
        if request.temperature?.isWarm == true, item.warmth == .heavy {
            value -= 3
        }
        return value
    }

    private func describe(_ draft: OutfitDraft, items: [ClothingItem], curated: Bool) -> OutfitDraft {
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        var next = draft
        for index in next.pieces.indices {
            if let item = byID[next.pieces[index].itemID] {
                next.pieces[index].itemName = item.name
            }
        }
        let resolved = next.pieces.compactMap { piece -> (ClothingRole, ClothingItem)? in
            guard let item = byID[piece.itemID] else { return nil }
            return (piece.role, item)
        }
        let top = resolved.first { $0.0 == .top }?.1
        let bottom = resolved.first { $0.0 == .bottom }?.1
        let outer = resolved.first { $0.0 == .outerwear }?.1
        let shoesMissing = !resolved.contains { $0.0 == .footwear } && !items.contains { $0.category == .shoes && $0.status == .active }

        if !curated, let top, let bottom {
            next.name = "\(top.name) with \(bottom.name)"
            next.explanation = explanation(top: top, bottom: bottom, outer: outer)
            if let topFormality = top.formality, let bottomFormality = bottom.formality, abs(topFormality.rank - bottomFormality.rank) >= 2 {
                next.adjustments = "The formality is mixed because the closet does not have a closer pairing."
            }
            if outer != nil {
                next.layering = "Wear \(outer!.name.lowercased()) over \(top.name.lowercased())."
            }
        }

        var missing: [ClothingCategory] = []
        if top == nil { missing.append(.tops) }
        if bottom == nil { missing.append(.bottoms) }
        if shoesMissing { missing.append(.shoes) }
        next.missingCategories = missing
        if shoesMissing {
            let shoeNote = "Footwear is not in this wardrobe yet."
            if let adjustments = next.adjustments, !adjustments.isEmpty, !adjustments.contains(shoeNote) {
                next.adjustments = adjustments + " " + shoeNote
            } else if next.adjustments == nil || next.adjustments?.isEmpty == true {
                next.adjustments = shoeNote
            }
        }
        next.isCurated = curated
        return next
    }

    private func explanation(top: ClothingItem, bottom: ClothingItem, outer: ClothingItem?) -> String {
        let topName = top.name.lowercased()
        let bottomName = bottom.name.lowercased()
        var sentence = "The \(topName) works with the \(bottomName)"
        if let topColor = top.primaryColor, let bottomColor = bottom.primaryColor,
           topColor.caseInsensitiveCompare(bottomColor) != .orderedSame {
            sentence += " because \(topColor.lowercased()) against \(bottomColor.lowercased()) keeps the contrast specific."
        } else {
            sentence += " because they stay in one color range."
        }
        if let outer {
            sentence += " The \(outer.name.lowercased()) is the only outer layer."
        }
        return sentence
    }

    private func styleName(for pieces: [OutfitPieceRef], items: [ClothingItem]) -> String {
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        let tags = pieces.compactMap { byID[$0.itemID]?.styleTags.first }
        if tags.contains("office") || tags.contains("classic") { return "Tailored" }
        if pieces.contains(where: { $0.role == .outerwear }) { return "Layered" }
        return "Relaxed"
    }
}
