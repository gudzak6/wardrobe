import SwiftUI

struct SocialComingSoonView: View {
    var body: some View {
        NavigationStack {
            VStack(spacing: RotationSpace.md) {
                Spacer()
                Image(systemName: "person.2")
                    .font(.system(size: 34, weight: .regular))
                    .foregroundStyle(RotationColor.ink)
                    .frame(width: 80, height: 80)
                    .background(Circle().fill(RotationColor.well))
                    .accessibilityHidden(true)
                MetaLabel(text: "Coming soon")
                Text("Social")
                    .font(RotationFont.display)
                    .foregroundStyle(RotationColor.ink)
                Text("Share outfits, follow friends, and see how others wear what they own. We're still building it.")
                    .font(RotationFont.body)
                    .foregroundStyle(RotationColor.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Spacer()
            }
            .padding(.horizontal, RotationSpace.xl)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RotationColor.canvas)
            .toolbar(.hidden, for: .navigationBar)
        }
    }
}
