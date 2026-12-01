import SwiftUI
import UIKit

struct PurchaseAnalysisView: View {
    var product: ProspectiveProduct
    var image: UIImage?
    var analysis: PurchaseAnalysis
    var similar: [SimilarityMatch]
    var compatible: [ClothingItem]
    var wardrobe: [ClothingItem]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RotationSpace.lg) {
                header
                recommendation
                if !analysis.reasonsToBuy.isEmpty {
                    reasonList("Reasons to buy", analysis.reasonsToBuy)
                }
                if !analysis.reasonsToSkip.isEmpty {
                    reasonList("Reasons not to buy", analysis.reasonsToSkip)
                }
                scores
                ownedRow("Similar pieces you own", items: resolved(similar.map(\.itemID)), notes: similarNotes)
                ownedRow("Compatible pieces", items: citedCompatible, notes: [:])
                outfits
                gap
                if !analysis.missing.isEmpty {
                    reasonList("Missing information", analysis.missing)
                }
            }
            .padding(RotationSpace.lg)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: RotationSpace.sm) {
            Group {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                } else {
                    RemoteProductImage(urlString: product.imageURL, name: product.name)
                }
            }
            .frame(maxHeight: 320)
            Text(product.name.isEmpty ? "Untitled product" : product.name)
                .font(RotationFont.headline)
                .foregroundStyle(RotationColor.ink)
            if !product.brand.isEmpty {
                Text(product.brand)
                    .font(RotationFont.body)
                    .foregroundStyle(RotationColor.secondary)
            }
            Text(product.priceLine ?? "Price not listed")
                .font(RotationFont.body)
                .foregroundStyle(RotationColor.ink)
        }
    }

    private var recommendation: some View {
        VStack(alignment: .leading, spacing: RotationSpace.xs) {
            Text(analysis.recommendation.title)
                .font(RotationFont.display)
                .foregroundStyle(RotationColor.ink)
            Text("\(analysis.overall) / 100")
                .font(RotationFont.section)
                .foregroundStyle(RotationColor.ink)
            Text(analysis.summary)
                .font(RotationFont.body)
                .foregroundStyle(RotationColor.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let confidence = analysis.confidence {
                Text("Confidence \(Int((confidence * 100).rounded()))%")
                    .font(RotationFont.meta)
                    .foregroundStyle(RotationColor.tertiary)
            }
        }
    }

    private var scores: some View {
        VStack(alignment: .leading, spacing: RotationSpace.xs) {
            SectionHeading(title: "Scores")
            scoreLine("Uniqueness", analysis.uniqueness)
            scoreLine("Versatility", analysis.versatility)
            scoreLine("Style", analysis.style)
            scoreLine("Wardrobe gap", analysis.gapScore)
            scoreLine("Value", analysis.value)
        }
    }

    private var outfits: some View {
        VStack(alignment: .leading, spacing: RotationSpace.sm) {
            SectionHeading(title: "Possible outfits")
            if analysis.outfits.isEmpty {
                Text("No outfit combination was validated from clothes you already own.")
                    .font(RotationFont.body)
                    .foregroundStyle(RotationColor.secondary)
            } else {
                Text(combinationLine)
                    .font(.subheadline)
                    .foregroundStyle(RotationColor.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(analysis.outfits) { outfit in
                    VStack(alignment: .leading, spacing: RotationSpace.xxs) {
                        Text(outfit.name)
                            .font(.body.weight(.medium))
                            .foregroundStyle(RotationColor.ink)
                        Text(outfit.alreadyPossible
                             ? "A similar piece you own could already make this combination."
                             : "This combination needs the new piece.")
                            .font(.subheadline)
                            .foregroundStyle(RotationColor.secondary)
                        Text(resolved(outfit.itemIDs).map(\.name).joined(separator: ", "))
                            .font(RotationFont.meta)
                            .foregroundStyle(RotationColor.tertiary)
                        if !outfit.note.isEmpty {
                            Text(outfit.note)
                                .font(.subheadline)
                                .foregroundStyle(RotationColor.secondary)
                        }
                    }
                    .padding(.vertical, RotationSpace.xs)
                }
            }
        }
    }

    private var gap: some View {
        VStack(alignment: .leading, spacing: RotationSpace.xs) {
            SectionHeading(title: "Wardrobe gap")
            Text(analysis.gap ?? "No alternative gap was identified.")
                .font(RotationFont.body)
                .foregroundStyle(RotationColor.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var combinationLine: String {
        let fresh = analysis.newCombinationCount
        let existing = analysis.alreadyPossibleCount
        let freshLabel = fresh == 1 ? "combination needs" : "combinations need"
        let existingLabel = existing == 1 ? "combination could" : "combinations could"
        return "\(fresh) validated \(freshLabel) this purchase. \(existing) \(existingLabel) already be made with a similar piece."
    }

    private var citedCompatible: [ClothingItem] {
        let cited = resolved(analysis.compatibleIDs)
        return cited.isEmpty ? compatible : cited
    }

    private var similarNotes: [UUID: String] {
        Dictionary(uniqueKeysWithValues: similar.map { match in
            (match.itemID, match.matchingAttributes.joined(separator: ", "))
        })
    }

    private func ownedRow(_ title: String, items: [ClothingItem], notes: [UUID: String]) -> some View {
        VStack(alignment: .leading, spacing: RotationSpace.sm) {
            SectionHeading(title: title)
            if items.isEmpty {
                Text("None confirmed.")
                    .font(RotationFont.body)
                    .foregroundStyle(RotationColor.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: RotationSpace.md) {
                        ForEach(items) { item in
                            VStack(alignment: .leading, spacing: RotationSpace.xxs) {
                                ClothingTile(item: item)
                                if let note = notes[item.id], !note.isEmpty {
                                    Text(note)
                                        .font(RotationFont.meta)
                                        .foregroundStyle(RotationColor.tertiary)
                                        .frame(width: 140, alignment: .leading)
                                }
                            }
                            .frame(width: 140)
                        }
                    }
                }
            }
        }
    }

    private func reasonList(_ title: String, _ reasons: [String]) -> some View {
        VStack(alignment: .leading, spacing: RotationSpace.xs) {
            SectionHeading(title: title)
            ForEach(reasons, id: \.self) { reason in
                Text(reason)
                    .font(RotationFont.body)
                    .foregroundStyle(RotationColor.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func scoreLine(_ title: String, _ value: Double?) -> some View {
        HStack {
            Text(title)
                .font(RotationFont.body)
                .foregroundStyle(RotationColor.ink)
            Spacer()
            Text(value.map { "\(Int($0.rounded()))" } ?? "—")
                .font(RotationFont.body)
                .foregroundStyle(RotationColor.secondary)
        }
    }

    private func resolved(_ ids: [UUID]) -> [ClothingItem] {
        let byID = Dictionary(uniqueKeysWithValues: wardrobe.map { ($0.id, $0) })
        return ids.compactMap { byID[$0] }
    }
}
