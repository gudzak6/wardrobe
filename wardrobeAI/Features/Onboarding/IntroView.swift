import SwiftUI

/// The feature tour shown once, before sign-in. The phone screens are drawn, not screenshots.
struct IntroFlow: View {
    /// Called with `true` when the tour ends on "Build my wardrobe", `false` on Skip.
    var onFinish: (_ createAccount: Bool) -> Void

    @State private var page = 0
    private let pageCount = 5

    var body: some View {
        VStack(spacing: RotationSpace.md) {
            HStack {
                Spacer()
                Button("Skip") { onFinish(false) }
                    .font(.subheadline.weight(.semibold))
                    .underline()
                    .foregroundStyle(RotationColor.ink)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .padding(.horizontal, RotationSpace.lg)

            TabView(selection: $page) {
                WelcomePage().tag(0)
                FeaturePage(
                    title: "Build your closet",
                    message: "Add your clothes with a photo, product link, or QR code.",
                    screen: { AddItemScreen() }
                ).tag(1)
                FeaturePage(
                    title: "Get daily outfits",
                    message: "Receive 3 personalized outfit ideas, tailored to your closet and style.",
                    screen: { TodayScreen() }
                ).tag(2)
                FeaturePage(
                    title: "Meet your AI stylist",
                    message: "Select any piece and discover new ways to wear it.",
                    screen: { StylistScreen() }
                ).tag(3)
                FeaturePage(
                    title: "Shop smarter",
                    message: "Check if a potential purchase complements your wardrobe and is a good fit.",
                    screen: { ShopScreen() }
                ).tag(4)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            PageDots(count: pageCount, current: page)

            Button(page == pageCount - 1 ? "Build my wardrobe" : "Next") {
                if page == pageCount - 1 {
                    onFinish(true)
                } else {
                    withAnimation(.easeInOut(duration: 0.3)) { page += 1 }
                }
            }
            .buttonStyle(IntroPrimaryButton())
            .padding(.horizontal, RotationSpace.lg)
            .padding(.bottom, RotationSpace.sm)
        }
        .background(RotationColor.canvas)
        .sensoryFeedback(.selection, trigger: page)
    }
}

// MARK: - Pages

private struct WelcomePage: View {
    var body: some View {
        VStack(spacing: RotationSpace.md) {
            Text("R")
                .font(.system(size: 34, weight: .semibold, design: .serif))
                .italic()
                .foregroundStyle(RotationColor.canvas)
                .frame(width: 72, height: 72)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(RotationColor.ink))
                .accessibilityHidden(true)
            Text("Welcome to\nRotation")
                .font(RotationFont.display.weight(.semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(RotationColor.ink)
            Text("Your personal wardrobe\nand AI stylist.")
                .font(RotationFont.body)
                .multilineTextAlignment(.center)
                .foregroundStyle(RotationColor.secondary)
            Spacer(minLength: RotationSpace.md)
            ZStack {
                GarmentIllustration(item: IntroGarments.sweater)
                    .frame(width: 170)
                    .rotationEffect(.degrees(-8))
                    .offset(x: -70, y: -20)
                GarmentIllustration(item: IntroGarments.trousers)
                    .frame(width: 190)
                    .rotationEffect(.degrees(6))
                    .offset(x: 80, y: 10)
                GarmentIllustration(item: IntroGarments.sneakers)
                    .frame(width: 130)
                    .offset(x: 5, y: 70)
            }
            .frame(maxWidth: .infinity, maxHeight: 300)
            .accessibilityHidden(true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, RotationSpace.lg)
        .accessibilityElement(children: .combine)
    }
}

private struct FeaturePage<Screen: View>: View {
    let title: String
    let message: String
    @ViewBuilder var screen: () -> Screen

    var body: some View {
        VStack(spacing: RotationSpace.sm) {
            Text(title)
                .font(RotationFont.title.weight(.semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(RotationColor.ink)
            Text(message)
                .font(RotationFont.body)
                .multilineTextAlignment(.center)
                .foregroundStyle(RotationColor.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, RotationSpace.md)
            PhoneFrame(content: screen)
                .padding(.top, RotationSpace.md)
                .accessibilityHidden(true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, RotationSpace.lg)
    }
}

// MARK: - Phone mockups

private struct PhoneFrame<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text("9:41").font(.system(size: 10, weight: .semibold))
                Spacer()
                HStack(spacing: 3) {
                    Image(systemName: "cellularbars")
                    Image(systemName: "wifi")
                    Image(systemName: "battery.100")
                }
                .font(.system(size: 9))
            }
            .foregroundStyle(RotationColor.ink)
            content()
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .frame(maxWidth: 250, maxHeight: 400, alignment: .top)
        .background(RotationColor.canvas)
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .stroke(RotationColor.ink, lineWidth: 5)
        )
        .shadow(color: .black.opacity(0.08), radius: 16, y: 8)
    }
}

private struct AddItemScreen: View {
    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Text("Add item").font(.system(size: 12, weight: .semibold))
                HStack {
                    Image(systemName: "chevron.left").font(.system(size: 11, weight: .semibold))
                    Spacer()
                }
            }
            .padding(.bottom, 4)
            row("camera", "Take a photo")
            row("link", "Paste a product link")
            row("qrcode.viewfinder", "Scan a QR code")
            GarmentIllustration(item: IntroGarments.sweater)
                .padding(12)
                .frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(RotationColor.well))
        }
        .foregroundStyle(RotationColor.ink)
    }

    private func row(_ icon: String, _ title: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 12)).frame(width: 18)
            Text(title).font(.system(size: 11, weight: .medium))
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(RotationColor.hairline, lineWidth: 1))
    }
}

private struct TodayScreen: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Today").font(.system(size: 18, weight: .semibold, design: .serif))
                Spacer()
                Image(systemName: "calendar").font(.system(size: 12))
            }
            HStack(spacing: 6) {
                ForEach(1...3, id: \.self) { index in
                    Text("Outfit \(index)")
                        .font(.system(size: 9, weight: index == 1 ? .semibold : .regular))
                        .padding(.vertical, 4)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(index == 1 ? RotationColor.well : .clear)
                        )
                        .overlay(alignment: .bottom) {
                            if index == 1 { Rectangle().fill(RotationColor.ink).frame(height: 1.5) }
                        }
                }
            }
            HStack(alignment: .bottom, spacing: 4) {
                VStack(spacing: 0) {
                    GarmentIllustration(item: IntroGarments.sweater)
                    GarmentIllustration(item: IntroGarments.sneakers).frame(width: 60)
                }
                GarmentIllustration(item: IntroGarments.trousers)
            }
            .frame(maxHeight: 150)
            VStack(alignment: .leading, spacing: 4) {
                Label("Why it works", systemImage: "sparkles")
                    .font(.system(size: 10, weight: .semibold))
                Text("A clean, elevated casual look that's versatile and comfortable.")
                    .font(.system(size: 9))
                    .foregroundStyle(RotationColor.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(RotationColor.hairline, lineWidth: 1))
        }
        .foregroundStyle(RotationColor.ink)
    }
}

private struct StylistScreen: View {
    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Image(systemName: "chevron.left").font(.system(size: 11, weight: .semibold))
                Spacer()
                Image(systemName: "heart.fill").font(.system(size: 12))
            }
            GarmentIllustration(item: IntroGarments.sweater)
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: 130)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(RotationColor.well))
            Label("Style this for me", systemImage: "sparkles")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(RotationColor.canvas)
                .frame(maxWidth: .infinity, minHeight: 30)
                .background(Capsule().fill(RotationColor.ink))
            HStack(spacing: 6) {
                outfit(IntroGarments.jacket, IntroGarments.jeans)
                outfit(IntroGarments.sweater, IntroGarments.trousers)
                outfit(IntroGarments.coat, IntroGarments.jeans)
            }
        }
        .foregroundStyle(RotationColor.ink)
    }

    private func outfit(_ top: ClothingItem, _ bottom: ClothingItem) -> some View {
        VStack(spacing: 0) {
            GarmentIllustration(item: top)
            GarmentIllustration(item: bottom)
        }
        .padding(4)
        .frame(maxWidth: .infinity, maxHeight: 110)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(RotationColor.well))
    }
}

private struct ShopScreen: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                GarmentIllustration(item: IntroGarments.jacket)
                    .padding(8)
                    .frame(width: 90, height: 100)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(RotationColor.well))
                VStack(alignment: .leading, spacing: 6) {
                    Text("Good buy?").font(.system(size: 13, weight: .semibold, design: .serif))
                    Label("Yes", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color(red: 0.16, green: 0.48, blue: 0.28))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color(red: 0.86, green: 0.93, blue: 0.86)))
                }
            }
            Rectangle().fill(RotationColor.hairline).frame(height: 1)
            check("Works with 8+ items in your closet")
            check("Fits your color palette")
            check("Adds versatility to your looks")
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(RotationColor.hairline, lineWidth: 1))
        .foregroundStyle(RotationColor.ink)
    }

    private func check(_ text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark").font(.system(size: 9, weight: .bold))
            Text(text).font(.system(size: 10))
        }
    }
}

// MARK: - Shared pieces

private struct PageDots: View {
    let count: Int
    let current: Int

    var body: some View {
        HStack(spacing: 8) {
            ForEach(0..<count, id: \.self) { index in
                Circle()
                    .fill(index == current ? RotationColor.ink : RotationColor.hairline)
                    .frame(width: 7, height: 7)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: current)
        .accessibilityElement()
        .accessibilityLabel("Page \(current + 1) of \(count)")
    }
}

private struct IntroPrimaryButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(RotationColor.canvas)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(RotationColor.ink.opacity(configuration.isPressed ? 0.82 : 1)))
    }
}

/// Sample garments for artwork when the closet has nothing to draw. They are never saved to a closet.
enum IntroGarments {
    static let sweater = make("Olive Crewneck Sweater", .tops, .sweater, "#3F4A35", pattern: "Ribbed")
    static let trousers = make("Navy Trousers", .bottoms, .trousers, "#232A3D")
    static let sneakers = make("White Leather Sneakers", .shoes, .sneakers, "#EEEBE4", accents: ["Black"])
    static let jacket = make("Navy Harrington Jacket", .outerwear, .jacket, "#27324A")
    static let jeans = make("Indigo Jeans", .bottoms, .jeans, "#34476B")
    static let coat = make("Camel Overcoat", .outerwear, .coat, "#A9845A")

    private static func make(_ name: String, _ category: ClothingCategory, _ subcategory: ClothingSubcategory, _ hex: String, accents: [String] = [], pattern: String = "Solid") -> ClothingItem {
        var item = ClothingItem.draft(source: .manual)
        item.name = name
        item.category = category
        item.subcategory = subcategory
        item.colorHex = hex
        item.secondaryColors = accents
        item.pattern = pattern
        return item
    }
}
