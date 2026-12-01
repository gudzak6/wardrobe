import SwiftData
import SwiftUI

@main
struct wardrobeAIApp: App {
    private let container = Persistence.makeContainer()

    init() {
        RotationTheme.applyChrome()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(container)
    }
}
