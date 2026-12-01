import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @State private var page = 0
    @State private var showsAccount = false
    @State private var accountIntent: AccountIntent = .create

    private let pages: [(title: String, message: String, imageName: String)] = [
        (
            "Your entire wardrobe, in your pocket.",
            "Photograph what you own. Rotation keeps it in one quiet closet.",
            "White T-shirt"
        ),
        (
            "Discover new ways to wear what you own.",
            "Outfits are built only from pieces already in your wardrobe.",
            "Cream knit sweater"
        ),
        (
            "Make every new purchase work with your wardrobe.",
            "When something new arrives, see how it sits with the clothes you already wear.",
            "Beige overcoat"
        )
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Rotation")
                    .font(.subheadline.weight(.medium))
                    .tracking(1.2)
                    .textCase(.uppercase)
                    .foregroundStyle(RotationColor.secondary)
                Spacer()
                Text("\(page + 1) / \(pages.count)")
                    .font(.caption)
                    .foregroundStyle(RotationColor.tertiary)
            }
            .padding(.horizontal, RotationSpace.lg)
            .padding(.top, RotationSpace.md)

            TabView(selection: $page) {
                ForEach(Array(pages.enumerated()), id: \.offset) { index, page in
                    onboardingPage(page, index: index)
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            if page == pages.count - 1 {
                VStack(spacing: RotationSpace.xs) {
                    Button("Open my closet") {
                        try? environment.enterPersonalWardrobe()
                    }
                    .buttonStyle(RotationPrimaryButton())

                    Button("Explore the demo wardrobe") {
                        try? environment.enterDemo()
                    }
                    .buttonStyle(RotationQuietButton())

                    HStack(spacing: RotationSpace.lg) {
                        Button("Create an account") {
                            accountIntent = .create
                            showsAccount = true
                        }
                        Button("Sign in") {
                            accountIntent = .signIn
                            showsAccount = true
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(RotationColor.ink)
                    .frame(minHeight: 44)
                }
                .padding(.horizontal, RotationSpace.lg)
                .padding(.bottom, RotationSpace.lg)
            } else {
                Button("Continue") { page = min(page + 1, pages.count - 1) }
                    .buttonStyle(RotationPrimaryButton())
                    .padding(.horizontal, RotationSpace.lg)
                    .padding(.bottom, RotationSpace.lg)
            }
        }
        .background(RotationColor.canvas)
        .sheet(isPresented: $showsAccount) {
            AuthenticationView(intent: accountIntent)
        }
    }

    private func onboardingPage(_ page: (title: String, message: String, imageName: String), index: Int) -> some View {
        VStack(alignment: .leading, spacing: RotationSpace.lg) {
            ClothingImage(name: page.imageName, filename: imageFilename(named: page.imageName), maxPixel: 1200)
                .aspectRatio(RotationImageRatio.editorial, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: RotationRadius.hairline, style: .continuous))
            Text(page.title)
                .font(RotationFont.title)
                .foregroundStyle(RotationColor.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(page.message)
                .font(RotationFont.body)
                .foregroundStyle(RotationColor.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, RotationSpace.lg)
        .padding(.top, RotationSpace.lg)
    }

    private func imageFilename(named name: String) -> String? {
        (try? DemoCatalog.load())?.items.first { $0.name == name }?.imageFilename
    }
}

enum AccountIntent: String, Identifiable {
    case create, signIn
    var id: String { rawValue }
}
