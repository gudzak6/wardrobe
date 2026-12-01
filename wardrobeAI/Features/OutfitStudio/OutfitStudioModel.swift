import Combine
import Foundation

enum StudioMode: String, CaseIterable, Identifiable {
    case dressMe
    case styleThis
    case complete
    case occasion

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dressMe: "Dress me"
        case .styleThis: "Style this"
        case .complete: "Complete"
        case .occasion: "Occasion"
        }
    }
}

@MainActor
final class OutfitStudioModel: ObservableObject {
    @Published var mode: StudioMode = .dressMe
    @Published var occasion: Occasion = .weekend
    @Published var anchorID: UUID?
    @Published var selectedIDs: Set<UUID> = []
    @Published var lockedIDs: Set<UUID> = []
    @Published var step = 0
    @Published var request = StylingRequest()
    @Published var draft: OutfitDraft?
    @Published var alternatives: [OutfitDraft] = []
    @Published var feedback = 0
    /// Pushes the outfit builder inside the AI Stylist tab.
    @Published var showsEditor = false
    private var didLoadProfile = false
    private var keepsLoadedDraft = false
    private var skipsNextRemote = false

    func focus(on itemID: UUID) {
        mode = .styleThis
        anchorID = itemID
        step = 0
    }

    func refresh(items: [ClothingItem], profile: UserProfile) {
        if !didLoadProfile {
            request.aesthetics = profile.aesthetics
            request.preferredColors = profile.preferredColors
            didLoadProfile = true
        }
        if keepsLoadedDraft {
            keepsLoadedDraft = false
            return
        }
        let stylist = DeterministicStylist()
        let active = items.filter { $0.status == .active }
        let drafts: [OutfitDraft]
        switch mode {
        case .dressMe:
            drafts = stylist.dailyOutfits(items: active, request: request, rotation: step)
        case .styleThis:
            guard let anchorID, let anchor = active.first(where: { $0.id == anchorID }) else {
                draft = nil
                alternatives = []
                return
            }
            drafts = stylist.outfits(items: active, request: request, anchors: [anchor], step: step)
        case .complete:
            let anchors = active.filter { selectedIDs.contains($0.id) }
            guard !anchors.isEmpty else {
                draft = nil
                alternatives = []
                return
            }
            drafts = stylist.outfits(items: active, request: request, anchors: anchors, step: step)
        case .occasion:
            var ask = request
            ask.occasion = occasion
            drafts = stylist.dailyOutfits(items: active, request: ask, rotation: step)
        }
        draft = applyLocks(to: drafts.first)
        alternatives = Array(drafts.dropFirst())
    }

    var remoteToken: String {
        "\(mode.rawValue)|\(step)|\(anchorID?.uuidString ?? "")|\(occasion.rawValue)|\(selectedIDs.count)"
    }

    func applyRemote(items: [ClothingItem], profile: UserProfile) async {
        if skipsNextRemote {
            skipsNextRemote = false
            return
        }
        let token = remoteToken
        var ask = request
        if !didLoadProfile {
            ask.aesthetics = profile.aesthetics
            ask.preferredColors = profile.preferredColors
        }
        if mode == .occasion { ask.occasion = occasion }
        if mode == .styleThis, let anchorID { ask.requiredIDs = [anchorID] }
        if mode == .complete { ask.requiredIDs = Array(selectedIDs) }
        ask.lockedIDs.formUnion(lockedIDs)
        guard let drafts = await GeminiGateway.outfits(items: items, request: ask) else { return }
        guard token == remoteToken else { return }
        draft = applyLocks(to: drafts.first)
        alternatives = Array(drafts.dropFirst())
    }

    func regenerate(items: [ClothingItem]) {
        guard let draft else {
            step += 1
            feedback += 1
            return
        }
        if mode == .dressMe || mode == .occasion {
            step += 1
        } else {
            var ask = request
            ask.lockedIDs.formUnion(lockedIDs)
            for piece in draft.pieces where piece.isLocked {
                ask.lockedIDs.insert(piece.itemID)
            }
            self.draft = applyLocks(to: DeterministicStylist().regenerate(draft, items: items, request: ask, step: step + 1))
            step += 1
        }
        feedback += 1
    }

    func toggleLock(itemID: UUID) {
        if lockedIDs.contains(itemID) {
            lockedIDs.remove(itemID)
        } else {
            lockedIDs.insert(itemID)
        }
        draft = applyLocks(to: draft)
    }

    func replace(pieceID: UUID, with item: ClothingItem, wardrobe: [ClothingItem]) {
        guard var current = draft, let index = current.pieces.firstIndex(where: { $0.id == pieceID }) else { return }
        current.pieces[index].itemID = item.id
        current.pieces[index].itemName = item.name
        current.pieces[index].role = item.role
        current.isCurated = false
        draft = DeterministicStylist().labeled(current, items: wardrobe)
    }

    func remove(pieceID: UUID, wardrobe: [ClothingItem]) {
        guard var current = draft else { return }
        current.pieces.removeAll { piece in
            piece.id == pieceID && (piece.role == .outerwear || piece.role == .accessory)
        }
        for index in current.pieces.indices {
            current.pieces[index].order = index
        }
        draft = DeterministicStylist().labeled(current, items: wardrobe)
    }

    func useAlternative(_ alternative: OutfitDraft) {
        let previous = draft
        draft = applyLocks(to: alternative)
        alternatives.removeAll { $0.id == alternative.id }
        if let previous, previous.id != alternative.id {
            alternatives.insert(previous, at: 0)
        }
    }

    func load(_ outfit: Outfit) {
        holdLoadedDraft { load(saved: outfit) }
    }

    private func load(saved outfit: Outfit) {
        mode = .dressMe
        step = 0
        lockedIDs = Set(outfit.pieces.filter(\.isLocked).map(\.itemID))
        draft = applyLocks(to: OutfitDraft(
            id: outfit.id,
            name: outfit.name,
            occasion: outfit.occasion,
            style: outfit.style,
            explanation: outfit.explanation,
            layering: outfit.layering,
            adjustments: outfit.adjustments,
            pieces: outfit.pieces,
            missingCategories: [],
            isCurated: false
        ))
        alternatives = []
    }

    func load(draft incoming: OutfitDraft, occasion: Occasion) {
        holdLoadedDraft {
            mode = .occasion
            self.occasion = occasion
            step = 0
            lockedIDs = []
            draft = applyLocks(to: incoming)
            alternatives = []
        }
    }

    /// The Studio tab refreshes on appear; this keeps a handed-off outfit from being replaced by that refresh.
    private func holdLoadedDraft(_ load: () -> Void) {
        let token = remoteToken
        load()
        keepsLoadedDraft = true
        skipsNextRemote = token != remoteToken
    }

    private func applyLocks(to draft: OutfitDraft?) -> OutfitDraft? {
        guard var draft else { return nil }
        for index in draft.pieces.indices {
            draft.pieces[index].isLocked = lockedIDs.contains(draft.pieces[index].itemID)
        }
        return draft
    }
}
