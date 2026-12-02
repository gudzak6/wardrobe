import SwiftUI

struct ProfileView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var profile: ProfileStore
    @State private var name = ""
    @State private var confirmReset = false
    @State private var confirmDelete = false
    @State private var accountIntent: AccountIntent?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Name", text: $name)
                        .onChange(of: name) { _, newValue in
                            var copy = profile.profile
                            copy.displayName = newValue
                            try? profile.save(copy)
                        }
                    if session.mode == .demo {
                        Text("Demo wardrobe")
                            .font(.caption)
                            .foregroundStyle(RotationColor.secondary)
                    }
                    if let email = environment.accountEmail {
                        LabeledContent("Signed in", value: email)
                    } else {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Not signed in")
                            Text("Sign in to open your wardrobe.")
                                .font(.caption)
                                .foregroundStyle(RotationColor.secondary)
                        }
                        Button("Sign in") { accountIntent = .signIn }
                        Button("Create an account") { accountIntent = .create }
                    }
                } header: {
                    Text("Account")
                }

                Section {
                    NavigationLink("Style preferences") { StylePreferencesView() }
                    NavigationLink("Saved outfits") { SavedOutfitsView() }
                    // NavigationLink("Purchases") { PurchasesView() }
                    NavigationLink("Archived") { ArchivedClothingView() }
                    NavigationLink("Clothing illustrations") { GarmentIllustrationPreview() }
                    NavigationLink("Wardrobe") { WardrobeSummaryView() }
                    NavigationLink("Appearance") { AppearanceSettingsView() }
                }

                Section("Data") {
                    if session.mode == .demo {
                        Button("Reset demo wardrobe") { confirmReset = true }
                    }
                    Button("Delete account", role: .destructive) { confirmDelete = true }
                }

                Section {
                    Button(session.mode == .demo ? "Leave demo" : "Sign out") {
                        if session.mode == .demo {
                            session.signOut()
                        } else {
                            Task { await environment.signOut() }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(RotationColor.canvas)
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { name = profile.profile.displayName }
            .task { await environment.restoreRemoteSession() }
            .sheet(item: $accountIntent, onDismiss: {
                Task { await environment.restoreRemoteSession() }
            }) { intent in
                AuthenticationView(intent: intent)
            }
            .confirmationDialog("Reset the demo wardrobe?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Reset", role: .destructive) { try? environment.resetDemo() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Sample pieces return to their original details. Clothes you added yourself stay. Saved outfits that used a removed piece keep the outfit, without that photograph.")
            }
            .confirmationDialog("Delete everything on this device?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete account", role: .destructive) {
                    Task { try? await environment.deleteAccount() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes the closet, saved outfits, and preferences on this device, and signs out of Supabase. The cloud user is not deleted.")
            }
        }
    }
}

struct WardrobeSummaryView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var closet: ClosetStore
    @EnvironmentObject private var outfits: OutfitStore

    var body: some View {
        let items = closet.visible(to: session)
        List {
            stat("Pieces", items.count)
            ForEach(ClothingCategory.allCases) { category in
                stat(category.title, items.filter { $0.category == category }.count)
            }
            stat("Saved outfits", outfits.visible(to: session, closet: closet.items).count)
            stat("Times worn", outfits.wearEvents.count)
        }
        .scrollContentBackground(.hidden)
        .background(RotationColor.canvas)
        .navigationTitle("Wardrobe")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func stat(_ title: String, _ value: Int) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text("\(value)")
                .foregroundStyle(RotationColor.secondary)
        }
    }
}

struct AppearanceSettingsView: View {
    @EnvironmentObject private var session: SessionStore

    var body: some View {
        List {
            Picker("Appearance", selection: $session.appearance) {
                ForEach(AppearanceSetting.allCases) { setting in
                    Text(setting.title).tag(setting)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
        .scrollContentBackground(.hidden)
        .background(RotationColor.canvas)
        .navigationTitle("Appearance")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct StylePreferencesView: View {
    @EnvironmentObject private var profile: ProfileStore
    @State private var aesthetics: Set<String> = []
    @State private var colors: Set<String> = []
    @State private var occasions: Set<String> = []

    var body: some View {
        Form {
            Section("Aesthetic") {
                ForEach(StyleVocabulary.aesthetics, id: \.self) { name in
                    Toggle(name, isOn: binding(name, in: $aesthetics))
                }
            }
            Section("Colors") {
                ForEach(StyleVocabulary.colors, id: \.self) { name in
                    Toggle(name, isOn: binding(name, in: $colors))
                }
            }
            Section("Occasions") {
                ForEach(Occasion.allCases) { occasion in
                    Toggle(occasion.title, isOn: binding(occasion.title, in: $occasions))
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(RotationColor.canvas)
        .navigationTitle("Style")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            aesthetics = Set(profile.profile.aesthetics)
            colors = Set(profile.profile.preferredColors)
            occasions = Set(profile.profile.preferredOccasions)
        }
        .onChange(of: aesthetics) { _, _ in persist() }
        .onChange(of: colors) { _, _ in persist() }
        .onChange(of: occasions) { _, _ in persist() }
    }

    private func binding(_ name: String, in set: Binding<Set<String>>) -> Binding<Bool> {
        Binding(
            get: { set.wrappedValue.contains(name) },
            set: { isOn in
                if isOn { set.wrappedValue.insert(name) } else { set.wrappedValue.remove(name) }
            }
        )
    }

    private func persist() {
        var copy = profile.profile
        copy.aesthetics = StyleVocabulary.aesthetics.filter { aesthetics.contains($0) }
        copy.preferredColors = StyleVocabulary.colors.filter { colors.contains($0) }
        copy.preferredOccasions = Occasion.allCases.map(\.title).filter { occasions.contains($0) }
        try? profile.save(copy)
    }
}

struct ArchivedClothingView: View {
    @EnvironmentObject private var closet: ClosetStore
    @EnvironmentObject private var session: SessionStore

    var body: some View {
        let archived = closet.items.filter { session.visibleOwnerKeys.contains($0.ownerKey) && $0.status == .archived }
        Group {
            if archived.isEmpty {
                EmptyState(title: "Nothing archived", message: "Archived pieces leave the closet and daily outfits. The record stays until you delete it.")
                    .padding(RotationSpace.lg)
            } else {
                List(archived) { item in
                    NavigationLink(value: item.id) {
                        VStack(alignment: .leading) {
                            Text(item.name)
                            Text(item.category.title)
                                .font(.caption)
                                .foregroundStyle(RotationColor.secondary)
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .navigationDestination(for: UUID.self) { id in
                    ClothingDetailView(itemID: id)
                }
            }
        }
        .background(RotationColor.canvas)
        .navigationTitle("Archived")
        .navigationBarTitleDisplayMode(.inline)
    }
}
