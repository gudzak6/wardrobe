import SwiftUI

// Purchases is hidden for now. Restore this view and the Profile and Closet links to bring it back.
/*
struct PurchasesView: View {
    @EnvironmentObject private var purchases: PurchaseStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RotationSpace.lg) {
                Text("Purchases")
                    .font(RotationFont.display)
                    .foregroundStyle(RotationColor.ink)
                if purchases.purchases.isEmpty {
                    EmptyState(
                        title: "Nothing on order",
                        message: "Ordered, received, and returned purchases will live here. Pending and returned pieces stay out of daily outfits. Importing a purchase is the next stage, and it will not create a second closet record when you activate it."
                    )
                } else {
                    ForEach(purchases.purchases) { purchase in
                        VStack(alignment: .leading, spacing: RotationSpace.xxs) {
                            Text(purchase.productName)
                                .font(.body.weight(.medium))
                                .foregroundStyle(RotationColor.ink)
                            Text(purchase.status.title)
                                .font(.caption)
                                .foregroundStyle(RotationColor.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                }
            }
            .padding(RotationSpace.lg)
        }
        .background(RotationColor.canvas)
        .navigationTitle("Purchases")
        .navigationBarTitleDisplayMode(.inline)
    }
}
*/
