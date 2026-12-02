import SwiftUI

enum AccountIntent: String, Identifiable {
    case create, signIn
    var id: String { rawValue }
}

/// Shown once after an account is created. Collects a name, then points at an empty closet.
struct OnboardingView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var closet: ClosetStore
    @EnvironmentObject private var profile: ProfileStore
    @State private var name = ""
    @State private var step = 0
    @FocusState private var nameFocused: Bool

    private var closetIsEmpty: Bool {
        closet.visible(to: session).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Rotation")
                    .font(.subheadline.weight(.medium))
                    .tracking(1.2)
                    .textCase(.uppercase)
                    .foregroundStyle(RotationColor.secondary)
                Spacer()
                Text("\(step + 1) / 2")
                    .font(.caption)
                    .foregroundStyle(RotationColor.tertiary)
            }
            .padding(.horizontal, RotationSpace.lg)
            .padding(.top, RotationSpace.md)

            if step == 0 {
                nameStep
            } else {
                startStep
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RotationColor.canvas)
        .onAppear {
            if name.isEmpty { name = profile.profile.displayName }
            nameFocused = step == 0
        }
    }

    private var nameStep: some View {
        VStack(alignment: .leading, spacing: RotationSpace.lg) {
            Text("What should we call you?")
                .font(RotationFont.title)
                .foregroundStyle(RotationColor.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text("This is how Rotation greets you. It stays on this device with your closet.")
                .font(RotationFont.body)
                .foregroundStyle(RotationColor.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Your name", text: $name)
                .textContentType(.givenName)
                .font(RotationFont.body)
                .focused($nameFocused)
                .submitLabel(.continue)
                .onSubmit { continueFromName() }
            Spacer(minLength: 0)
            Button("Continue") { continueFromName() }
                .buttonStyle(RotationPrimaryButton())
                .disabled(trimmedName.isEmpty)
        }
        .padding(RotationSpace.lg)
    }

    private var startStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RotationSpace.lg) {
                Text(closetIsEmpty ? "\(trimmedName), your closet is empty." : "\(trimmedName), add what you wear.")
                    .font(RotationFont.title)
                    .foregroundStyle(RotationColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(closetIsEmpty
                     ? "A new account has no clothes yet. Add pieces you own, and Rotation will dress you from those only."
                     : "Outfits use only clothes in the closet. Add a top, bottoms, and shoes when you have them.")
                    .font(RotationFont.body)
                    .foregroundStyle(RotationColor.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                GettingStartedTasks(onAdd: { finish(openAdd: true) })
                Button("I'll add clothes later") { finish(openAdd: false) }
                    .buttonStyle(RotationQuietButton())
            }
            .padding(RotationSpace.lg)
        }
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func continueFromName() {
        guard !trimmedName.isEmpty else { return }
        nameFocused = false
        step = 1
    }

    private func finish(openAdd: Bool) {
        var copy = profile.profile
        copy.displayName = trimmedName
        try? profile.save(copy)
        session.openAddOnLaunch = openAdd
        session.needsOnboarding = false
    }
}

/// The empty-closet prompt. New accounts see this until they add enough clothes to dress.
struct GettingStartedTasks: View {
    var onAdd: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: RotationSpace.md) {
            Text("Start with a few pieces you wear")
                .font(RotationFont.section)
                .foregroundStyle(RotationColor.ink)
            task("Add a top", detail: "A shirt, knit, or tee you already own.")
            task("Add bottoms", detail: "Trousers, jeans, or shorts.")
            task("Add shoes when you have them", detail: "Outfits stay complete without a pair until then.")
            Button("Add a piece", action: onAdd)
                .buttonStyle(RotationPrimaryButton())
                .padding(.top, RotationSpace.xs)
        }
    }

    private func task(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.body.weight(.medium))
                .foregroundStyle(RotationColor.ink)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(RotationColor.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, RotationSpace.xs)
    }
}
