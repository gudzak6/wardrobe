import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(\.modelContext) private var modelContext
    @StateObject private var session = SessionStore()
    @State private var environment: AppEnvironment?
    @State private var didRestoreSession = false
    @State private var bootError: String?

    var body: some View {
        Group {
            if let environment, didRestoreSession {
                RootRouter()
                    .environmentObject(environment)
                    .environmentObject(environment.session)
                    .environmentObject(environment.closet)
                    .environmentObject(environment.outfits)
                    .environmentObject(environment.profile)
                    .environmentObject(environment.purchases)
                    .environmentObject(environment.daily)
                    .environmentObject(environment.personalStylist)
                    .environmentObject(environment.weather)
                    .environment(\.imageStore, environment.images)
            } else {
                VStack(alignment: .leading, spacing: RotationSpace.sm) {
                    Text("Rotation")
                        .font(RotationFont.display)
                        .foregroundStyle(RotationColor.ink)
                    if let bootError {
                        Text(bootError)
                            .font(.subheadline)
                            .foregroundStyle(RotationColor.secondary)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(RotationSpace.lg)
                .background(RotationColor.canvas)
            }
        }
        .preferredColorScheme(session.colorScheme)
        .task {
            guard environment == nil else { return }
            let app = AppEnvironment(context: modelContext, session: session)
            do {
                try app.bootstrap()
                environment = app
                await app.restoreRemoteSession()
                didRestoreSession = true
            } catch {
                bootError = "The wardrobe could not be opened."
            }
        }
    }
}

private struct RootRouter: View {
    @EnvironmentObject private var session: SessionStore

    var body: some View {
        Group {
            if session.mode == .signedOut {
                AccountGateView()
            } else if session.needsOnboarding {
                OnboardingView()
            } else {
                MainTabView()
            }
        }
        .background(RotationColor.canvas)
    }
}

struct MainTabView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var closet: ClosetStore
    @EnvironmentObject private var profile: ProfileStore
    @EnvironmentObject private var daily: DailyEditStore
    @StateObject private var tabs = TabRouter()
    @StateObject private var studio = OutfitStudioModel()

    var body: some View {
        TabView(selection: $tabs.tab) {
            TodayView()
                .tabItem { Label("Today", systemImage: "sun.horizon") }
                .tag(AppTab.today)
            ClosetView()
                .tabItem { Label("Closet", systemImage: "square.grid.2x2") }
                .tag(AppTab.closet)
            AddClothingView()
                .tabItem { Label("Add", systemImage: "plus") }
                .tag(AppTab.add)
            PersonalStylistView()
                .tabItem { Label("AI Stylist", systemImage: "sparkles") }
                .tag(AppTab.studio)
            ProfileView()
                .tabItem { Label("Profile", systemImage: "person") }
                .tag(AppTab.profile)
        }
        .tint(RotationColor.ink)
        .environmentObject(tabs)
        .environmentObject(studio)
        .sensoryFeedback(.selection, trigger: tabs.tab)
        .onAppear {
            if session.openAddOnLaunch {
                session.openAddOnLaunch = false
                tabs.tab = .add
            }
            studio.refresh(items: closet.visible(to: session), profile: profile.profile)
        }
        .task { await daily.prepare() }
    }
}
