import Auth
import Combine
import Supabase
import SwiftUI
import UserNotifications

enum AccountCredentials {
    struct PasswordRules: Equatable {
        var length: Bool
        var letterAndNumber: Bool
        var noSpaces: Bool
        var isValid: Bool { length && letterAndNumber && noSpaces }
    }

    static func emailIsValid(_ raw: String) -> Bool {
        let email = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !email.contains(where: \.isWhitespace), let at = email.firstIndex(of: "@") else { return false }
        let local = email[..<at]
        let domain = email[email.index(after: at)...]
        return local.count >= 1 && domain.contains(".") && !domain.hasPrefix(".") && !domain.hasSuffix(".")
    }

    static func passwordRules(_ password: String) -> PasswordRules {
        PasswordRules(
            length: password.count >= 8,
            letterAndNumber: password.contains(where: \.isLetter) && password.contains(where: \.isNumber),
            noSpaces: !password.isEmpty && !password.contains(where: \.isWhitespace)
        )
    }

    static func displayName(first: String, last: String) -> String {
        [first, last]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    static func hasSeparateName(first: String?, last: String?) -> Bool {
        let firstName = first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let lastName = last?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return !firstName.isEmpty && !lastName.isEmpty
    }

    static func metadataValue(_ metadata: [String: AnyJSON], key: String) -> String? {
        guard case .string(let value) = metadata[key] else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

@MainActor
final class AuthModel: ObservableObject {
    @Published var email = ""
    @Published var password = ""
    @Published var message: String?
    @Published var isWorking = false

    func signIn(environment: AppEnvironment) async -> Bool {
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let client = RotationSupabase.client else {
            message = "Add Supabase.plist with the project URL and publishable key, then run the app again."
            return false
        }
        guard AccountCredentials.emailIsValid(trimmedEmail), password.count >= 6 else {
            message = "Use the email and password for your account."
            return false
        }
        isWorking = true
        defer { isWorking = false }
        do {
            let response = try await client.auth.signIn(email: trimmedEmail, password: password)
            try environment.adoptAccount(userID: response.user.id, isNewAccount: false)
            try environment.enterPersonalWardrobe()
            environment.noteAccount(response.user)
            await environment.refreshAccountCloset()
            return true
        } catch {
            message = error.localizedDescription
            return false
        }
    }

    func sendReset() async -> Bool {
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let client = RotationSupabase.client else {
            message = "Add Supabase.plist with the project URL and publishable key, then run the app again."
            return false
        }
        guard AccountCredentials.emailIsValid(trimmedEmail) else {
            message = "Enter the email for your account."
            return false
        }
        isWorking = true
        defer { isWorking = false }
        do {
            try await client.auth.resetPasswordForEmail(trimmedEmail)
            message = "Check your email for a link to reset your password."
            return true
        } catch {
            message = error.localizedDescription
            return false
        }
    }

    func create(first: String, last: String, notifications: Bool, environment: AppEnvironment) async -> Bool {
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = AccountCredentials.displayName(first: first, last: last)
        guard let client = RotationSupabase.client else {
            message = "Add Supabase.plist with the project URL and publishable key, then run the app again."
            return false
        }
        guard AccountCredentials.emailIsValid(trimmedEmail), AccountCredentials.passwordRules(password).isValid, !name.isEmpty else {
            message = "Add your email, a password that meets the rules, and your name."
            return false
        }
        isWorking = true
        defer { isWorking = false }
        if notifications {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])
        }
        UserDefaults.standard.set(notifications, forKey: "rotation.notifications.enabled")
        do {
            let response = try await client.auth.signUp(
                email: trimmedEmail,
                password: password,
                data: [
                    "first_name": .string(first.trimmingCharacters(in: .whitespacesAndNewlines)),
                    "last_name": .string(last.trimmingCharacters(in: .whitespacesAndNewlines)),
                    "full_name": .string(name)
                ]
            )
            if response.session == nil {
                message = "Check your email to confirm this account, then sign in."
                return false
            }
            try environment.adoptAccount(userID: response.user.id, isNewAccount: true)
            try environment.enterPersonalWardrobe(seedCatalog: false)
            rememberName(from: response.user, environment: environment, fallback: name)
            environment.session.needsName = false
            environment.session.needsOnboarding = false
            await environment.refreshAccountCloset()
            return true
        } catch {
            message = error.localizedDescription
            return false
        }
    }

    private func rememberName(from user: User, environment: AppEnvironment, fallback: String) {
        let resolved = storedName(user) ?? fallback
        guard !resolved.isEmpty else { return }
        var copy = environment.profile.profile
        copy.displayName = resolved
        try? environment.profile.save(copy)
    }

    private func storedName(_ user: User) -> String? {
        if let full = AccountCredentials.metadataValue(user.userMetadata, key: "full_name") { return full }
        let joined = [
            AccountCredentials.metadataValue(user.userMetadata, key: "first_name"),
            AccountCredentials.metadataValue(user.userMetadata, key: "last_name"),
        ].compactMap { $0 }.joined(separator: " ")
        return joined.isEmpty ? nil : joined
    }
}

/// One step for an account created before first and last name. The closet stays on this user.
struct AccountNameView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @State private var firstName = ""
    @State private var lastName = ""
    @State private var message: String?
    @State private var isWorking = false
    @FocusState private var focused: NameField?

    private enum NameField { case first, last }

    private var canSave: Bool {
        AccountCredentials.hasSeparateName(first: firstName, last: lastName)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: RotationSpace.lg) {
            Spacer(minLength: RotationSpace.xl)
            VStack(alignment: .leading, spacing: RotationSpace.xs) {
                Text("Tell us your name")
                    .font(RotationFont.title)
                    .foregroundStyle(RotationColor.ink)
                Text("Your closet stays on this account. The name is how Rotation greets you.")
                    .font(RotationFont.body)
                    .foregroundStyle(RotationColor.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            AccountField(icon: "person") {
                TextField("First name", text: $firstName)
                    .textContentType(.givenName)
                    .focused($focused, equals: .first)
                    .submitLabel(.next)
                    .onSubmit { focused = .last }
            }
            AccountField(icon: "person") {
                TextField("Last name", text: $lastName)
                    .textContentType(.familyName)
                    .focused($focused, equals: .last)
                    .submitLabel(.done)
                    .onSubmit { Task { await save() } }
            }
            if let message {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(RotationColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(isWorking ? "Saving" : "Continue") {
                Task { await save() }
            }
            .buttonStyle(AccountPrimaryButton())
            .disabled(isWorking || !canSave)
            .opacity(canSave ? 1 : 0.45)
            Spacer()
        }
        .padding(RotationSpace.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RotationColor.canvas)
        .onAppear { focused = .first }
    }

    private func save() async {
        guard canSave, !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await environment.saveAccountName(first: firstName, last: lastName)
        } catch {
            message = "The name could not be saved. Check the connection and try again."
        }
    }
}

/// The first screen. The closet stays hidden until sign-in or account creation succeeds.
struct AccountGateView: View {
    @State private var creating: Bool

    init(startsCreating: Bool = false) {
        _creating = State(initialValue: startsCreating)
    }

    var body: some View {
        Group {
            if creating {
                SignupFlow(onExit: { creating = false })
            } else {
                SignInScreen(onCreate: { creating = true })
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RotationColor.canvas)
    }
}

struct AuthenticationView: View {
    @Environment(\.dismiss) private var dismiss
    let intent: AccountIntent
    var showsClose = true
    @State private var creating: Bool

    init(intent: AccountIntent, showsClose: Bool = true) {
        self.intent = intent
        self.showsClose = showsClose
        _creating = State(initialValue: intent == .create)
    }

    var body: some View {
        Group {
            if creating {
                SignupFlow(onExit: {
                    if intent == .create {
                        dismiss()
                    } else {
                        creating = false
                    }
                })
            } else {
                SignInScreen(onCreate: { creating = true }, onClose: showsClose ? { dismiss() } : nil)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RotationColor.canvas)
    }
}

struct SignupFlow: View {
    @EnvironmentObject private var environment: AppEnvironment
    @StateObject private var model = AuthModel()
    @State private var step = 0
    @State private var firstName = ""
    @State private var lastName = ""
    @State private var notifications = true
    @State private var revealPassword = false
    @FocusState private var focused: Field?

    var onExit: () -> Void

    private enum Field: Hashable {
        case email, password, first, last
    }

    var body: some View {
        VStack(alignment: .leading, spacing: RotationSpace.lg) {
            header
            Group {
                switch step {
                case 0: emailStep
                case 1: passwordStep
                case 2: nameStep
                default: notificationStep
                }
            }
            Spacer(minLength: 0)
            if let message = model.message, step == 3 {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(RotationColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(step == 3 ? "Create account" : "Next") {
                Task { await advance() }
            }
            .buttonStyle(AccountPrimaryButton())
            .disabled(!canAdvance || model.isWorking)
            if step == 3 {
                Text("By creating an account, you agree to Rotation's Terms of Service and Privacy Policy.")
                    .font(.caption)
                    .foregroundStyle(RotationColor.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(RotationSpace.lg)
        .onAppear { focused = .email }
    }

    private var header: some View {
        VStack(spacing: RotationSpace.md) {
            ZStack {
                Text("Create your account")
                    .font(.body.weight(.medium))
                    .foregroundStyle(RotationColor.ink)
                HStack {
                    Button(action: back) {
                        Image(systemName: "chevron.left")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(RotationColor.ink)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Back")
                    Spacer()
                }
            }
            HStack(spacing: 8) {
                ForEach(0..<4, id: \.self) { index in
                    Circle()
                        .fill(index == step ? RotationColor.ink : RotationColor.hairline)
                        .frame(width: 7, height: 7)
                }
            }
        }
    }

    private var emailStep: some View {
        VStack(alignment: .leading, spacing: RotationSpace.sm) {
            Text("What's your email?")
                .font(RotationFont.title)
                .foregroundStyle(RotationColor.ink)
            Text("We'll use this to create your account and keep your wardrobe in sync.")
                .font(RotationFont.body)
                .foregroundStyle(RotationColor.secondary)
                .fixedSize(horizontal: false, vertical: true)
            AccountField(icon: "envelope") {
                TextField("Email", text: $model.email)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.emailAddress)
                    .autocorrectionDisabled()
                    .focused($focused, equals: .email)
                    .submitLabel(.next)
                    .onSubmit { Task { await advance() } }
            }
        }
    }

    private var passwordStep: some View {
        let rules = AccountCredentials.passwordRules(model.password)
        return VStack(alignment: .leading, spacing: RotationSpace.sm) {
            Text("Create a password")
                .font(RotationFont.title)
                .foregroundStyle(RotationColor.ink)
            Text("Choose a secure password for your account.")
                .font(RotationFont.body)
                .foregroundStyle(RotationColor.secondary)
            AccountField(icon: "lock", trailing: passwordToggle) {
                Group {
                    if revealPassword {
                        TextField("Password", text: $model.password)
                    } else {
                        SecureField("Password", text: $model.password)
                    }
                }
                .textContentType(.newPassword)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focused, equals: .password)
                .submitLabel(.next)
                .onSubmit { Task { await advance() } }
            }
            VStack(alignment: .leading, spacing: RotationSpace.xs) {
                rule("At least 8 characters", met: rules.length)
                rule("One letter and one number", met: rules.letterAndNumber)
                rule("No spaces", met: rules.noSpaces)
            }
            .padding(RotationSpace.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(RotationColor.well))
        }
    }

    private var passwordToggle: some View {
        Button {
            revealPassword.toggle()
        } label: {
            Image(systemName: revealPassword ? "eye.slash" : "eye")
                .foregroundStyle(RotationColor.secondary)
                .frame(width: 44, height: 44)
        }
        .accessibilityLabel(revealPassword ? "Hide password" : "Show password")
    }

    private var nameStep: some View {
        VStack(alignment: .leading, spacing: RotationSpace.sm) {
            Text("Tell us your name")
                .font(RotationFont.title)
                .foregroundStyle(RotationColor.ink)
            Text("This helps personalize your experience.")
                .font(RotationFont.body)
                .foregroundStyle(RotationColor.secondary)
            AccountField(icon: "person") {
                TextField("First name", text: $firstName)
                    .textContentType(.givenName)
                    .focused($focused, equals: .first)
                    .submitLabel(.next)
                    .onSubmit { focused = .last }
            }
            AccountField(icon: "person") {
                TextField("Last name", text: $lastName)
                    .textContentType(.familyName)
                    .focused($focused, equals: .last)
                    .submitLabel(.next)
                    .onSubmit { Task { await advance() } }
            }
        }
    }

    private var notificationStep: some View {
        VStack(alignment: .leading, spacing: RotationSpace.md) {
            Text("Stay in the loop?")
                .font(RotationFont.title)
                .foregroundStyle(RotationColor.ink)
            Text("Get outfit ideas, new features, and wardrobe reminders.")
                .font(RotationFont.body)
                .foregroundStyle(RotationColor.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: RotationSpace.md) {
                Image(systemName: "bell")
                    .foregroundStyle(RotationColor.ink)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(RotationColor.well))
                Text("Enable notifications")
                    .font(RotationFont.body)
                    .foregroundStyle(RotationColor.ink)
                Spacer()
                Toggle("Enable notifications", isOn: $notifications)
                    .labelsHidden()
                    .tint(RotationColor.ink)
            }
            .padding(RotationSpace.md)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(RotationColor.hairline, lineWidth: 1))
        }
    }

    private var canAdvance: Bool {
        switch step {
        case 0: AccountCredentials.emailIsValid(model.email)
        case 1: AccountCredentials.passwordRules(model.password).isValid
        case 2:
            !firstName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !lastName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        default: true
        }
    }

    private func back() {
        model.message = nil
        if step == 0 {
            onExit()
        } else {
            step -= 1
            focusCurrent()
        }
    }

    private func advance() async {
        guard canAdvance, !model.isWorking else { return }
        model.message = nil
        if step < 3 {
            step += 1
            focusCurrent()
            return
        }
        _ = await model.create(first: firstName, last: lastName, notifications: notifications, environment: environment)
    }

    private func focusCurrent() {
        switch step {
        case 0: focused = .email
        case 1: focused = .password
        case 2: focused = .first
        default: focused = nil
        }
    }

    private func rule(_ title: String, met: Bool) -> some View {
        HStack(spacing: RotationSpace.xs) {
            Image(systemName: met ? "checkmark" : "circle")
                .font(.caption.weight(.semibold))
                .foregroundStyle(met ? RotationColor.ink : RotationColor.tertiary)
                .frame(width: 16)
            Text(title)
                .font(.subheadline)
                .foregroundStyle(met ? RotationColor.ink : RotationColor.secondary)
        }
    }
}

private struct SignInScreen: View {
    @EnvironmentObject private var environment: AppEnvironment
    @StateObject private var model = AuthModel()
    @State private var resetting = false
    @State private var revealPassword = false
    var onCreate: () -> Void
    var onClose: (() -> Void)?

    var body: some View {
        Group {
            if resetting {
                ResetPasswordScreen(email: $model.email, onExit: { resetting = false })
            } else {
                login
            }
        }
    }

    private var login: some View {
        VStack(spacing: RotationSpace.md) {
            if let onClose {
                HStack {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(RotationColor.ink)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Close")
                    Spacer()
                }
            }
            Spacer(minLength: RotationSpace.lg)
            VStack(spacing: RotationSpace.sm) {
                Text("R")
                    .font(.system(size: 34, weight: .semibold, design: .serif))
                    .foregroundStyle(RotationColor.canvas)
                    .frame(width: 72, height: 72)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(RotationColor.ink))
                Text("Rotation")
                    .font(RotationFont.display)
                    .foregroundStyle(RotationColor.ink)
                Text("Log in to your account")
                    .font(RotationFont.body)
                    .foregroundStyle(RotationColor.secondary)
            }
            VStack(spacing: RotationSpace.sm) {
                AccountField(icon: "envelope") {
                    TextField("Email", text: $model.email)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)
                        .autocorrectionDisabled()
                }
                AccountField(icon: "lock", trailing: passwordToggle) {
                    Group {
                        if revealPassword {
                            TextField("Password", text: $model.password)
                        } else {
                            SecureField("Password", text: $model.password)
                        }
                    }
                    .textContentType(.password)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                }
                Button("Forgot password?") {
                    model.message = nil
                    resetting = true
                }
                .font(.subheadline)
                .underline()
                .foregroundStyle(RotationColor.ink)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            if let message = model.message {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(RotationColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(model.isWorking ? "Logging in" : "Log in") {
                Task { _ = await model.signIn(environment: environment) }
            }
            .buttonStyle(AccountPrimaryButton())
            .disabled(model.isWorking)
            Button("Create a new account", action: onCreate)
                .buttonStyle(AccountSecondaryButton())
            Spacer(minLength: RotationSpace.xl)
        }
        .padding(RotationSpace.lg)
    }

    private var passwordToggle: some View {
        Button {
            revealPassword.toggle()
        } label: {
            Image(systemName: revealPassword ? "eye.slash" : "eye")
                .foregroundStyle(RotationColor.secondary)
                .frame(width: 44, height: 44)
        }
        .accessibilityLabel(revealPassword ? "Hide password" : "Show password")
    }
}

private struct ResetPasswordScreen: View {
    @Binding var email: String
    @StateObject private var model = AuthModel()
    var onExit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: RotationSpace.lg) {
            Button(action: onExit) {
                Image(systemName: "chevron.left")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(RotationColor.ink)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Back")
            Text("Reset your password")
                .font(RotationFont.title)
                .foregroundStyle(RotationColor.ink)
            Text("Enter your email and we'll send you a link to reset your password.")
                .font(RotationFont.body)
                .foregroundStyle(RotationColor.secondary)
                .fixedSize(horizontal: false, vertical: true)
            AccountField(icon: "envelope") {
                TextField("Email", text: $model.email)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.emailAddress)
                    .autocorrectionDisabled()
            }
            if let message = model.message {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(RotationColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(model.isWorking ? "Sending" : "Send reset link") {
                Task { _ = await model.sendReset() }
            }
            .buttonStyle(AccountPrimaryButton())
            .disabled(model.isWorking || !AccountCredentials.emailIsValid(model.email))
            .opacity(AccountCredentials.emailIsValid(model.email) ? 1 : 0.45)
            Spacer()
        }
        .padding(RotationSpace.lg)
        .onAppear {
            if model.email.isEmpty { model.email = email }
        }
        .onChange(of: model.email) { _, value in
            email = value
        }
    }
}

private struct AccountField<Content: View>: View {
    var icon: String
    var trailing: AnyView?
    @ViewBuilder var content: () -> Content

    init(icon: String, @ViewBuilder content: @escaping () -> Content) {
        self.icon = icon
        self.trailing = nil
        self.content = content
    }

    init<Trailing: View>(icon: String, trailing: Trailing, @ViewBuilder content: @escaping () -> Content) {
        self.icon = icon
        self.trailing = AnyView(trailing)
        self.content = content
    }

    var body: some View {
        HStack(spacing: RotationSpace.sm) {
            Image(systemName: icon)
                .foregroundStyle(RotationColor.secondary)
                .frame(width: 20)
            content()
                .font(RotationFont.body)
            if let trailing { trailing }
        }
        .padding(.horizontal, RotationSpace.md)
        .frame(minHeight: 54)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(RotationColor.hairline, lineWidth: 1)
        )
    }
}

private struct AccountPrimaryButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(RotationColor.canvas)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(RotationColor.ink.opacity(configuration.isPressed ? 0.82 : 1)))
    }
}

private struct AccountSecondaryButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(RotationColor.ink.opacity(configuration.isPressed ? 0.7 : 1))
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(RotationColor.well))
    }
}
