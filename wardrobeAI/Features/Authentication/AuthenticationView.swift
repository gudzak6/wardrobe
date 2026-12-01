import Auth
import Combine
import Supabase
import SwiftUI

@MainActor
final class AuthModel: ObservableObject {
    @Published var email = ""
    @Published var password = ""
    @Published var message: String?
    @Published var isWorking = false

    func submit(intent: AccountIntent, environment: AppEnvironment) async -> Bool {
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let client = RotationSupabase.client else {
            message = "Add Supabase.plist with the project URL and publishable key, then run the app again."
            return false
        }
        guard trimmedEmail.contains("@"), password.count >= 6 else {
            message = "Use an email address and a password of at least 6 characters."
            return false
        }

        isWorking = true
        defer { isWorking = false }
        do {
            switch intent {
            case .create:
                let response = try await client.auth.signUp(email: trimmedEmail, password: password)
                if response.session == nil {
                    message = "Check your email to confirm this account, then sign in."
                    return false
                }
            case .signIn:
                _ = try await client.auth.signIn(email: trimmedEmail, password: password)
            }
            try environment.enterPersonalWardrobe()
            return true
        } catch {
            message = error.localizedDescription
            return false
        }
    }
}

struct AuthenticationView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var environment: AppEnvironment
    @StateObject private var model = AuthModel()
    let intent: AccountIntent

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: RotationSpace.lg) {
                    Text(intent == .create ? "Create an account" : "Sign in")
                        .font(RotationFont.title)
                        .foregroundStyle(RotationColor.ink)
                    Text("Email and password are handled by Supabase. The publishable key stays in a local plist, and the session is stored in the Keychain. A service-role key is never placed in the app.")
                        .font(RotationFont.body)
                        .foregroundStyle(RotationColor.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    TextField("Email", text: $model.email)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)
                        .autocorrectionDisabled()
                        .font(RotationFont.body)
                    SecureField("Password", text: $model.password)
                        .textContentType(intent == .create ? .newPassword : .password)
                        .font(RotationFont.body)

                    if let message = model.message {
                        Text(message)
                            .font(.subheadline)
                            .foregroundStyle(RotationColor.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button(intent == .create ? "Create account" : "Sign in") {
                        Task {
                            if await model.submit(intent: intent, environment: environment) {
                                dismiss()
                            }
                        }
                    }
                    .buttonStyle(RotationPrimaryButton())
                    .disabled(model.isWorking)

                    Button("Explore the demo wardrobe") {
                        try? environment.enterDemo()
                        dismiss()
                    }
                    .buttonStyle(RotationQuietButton())
                }
                .padding(RotationSpace.lg)
            }
            .background(RotationColor.canvas)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }
}
