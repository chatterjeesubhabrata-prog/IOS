import SwiftUI

/// Signed-out screens: sign in, create an account, verify email, reset password.
struct AuthFlowView: View {
    let notice: String?
    @State private var path: [AuthStep] = []

    enum AuthStep: Hashable { case register, forgot, verify(String) }

    var body: some View {
        NavigationStack(path: $path) {
            LoginView(notice: notice, path: $path)
                .navigationDestination(for: AuthStep.self) { step in
                    switch step {
                    case .register: RegisterView(path: $path)
                    case .forgot: ForgotPasswordView()
                    case .verify(let email): VerifyPendingView(email: email)
                    }
                }
        }
    }
}

struct BrandHeader: View {
    @ScaledMetric(relativeTo: .largeTitle) private var logoSize: CGFloat = 88
    var body: some View {
        VStack(spacing: 8) {
            Image("Logo")
                .resizable().scaledToFit()
                .frame(width: min(logoSize, 160), height: min(logoSize, 160))
                .accessibilityHidden(true)
            Text("MyEnAb").font(.largeTitle.bold())
            Text("An inclusive community for people with disabilities, families and supporters.")
                .font(.subheadline).foregroundStyle(Color.subtle).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

struct LoginView: View {
    @Environment(AppModel.self) private var model
    let notice: String?
    @Binding var path: [AuthFlowView.AuthStep]
    @State private var email = ""
    @State private var password = ""
    @State private var showPassword = false
    @State private var busy = false
    @State private var error: String?
    @State private var needsVerification = false

    var body: some View {
        Form {
            Section { BrandHeader() }.listRowBackground(Color.clear)
            if let notice {
                Section { Label(notice, systemImage: "info.circle") }
            }
            Section {
                TextField("Email", text: $email, prompt: Prompt.text("Email"))
                    .textContentType(.username)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("login.email")
                HStack {
                    Group {
                        if showPassword { TextField("Password", text: $password, prompt: Prompt.text("Password")) } else { SecureField("Password", text: $password, prompt: Prompt.text("Password")) }
                    }
                    .textContentType(.password)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("login.password")
                    Button { showPassword.toggle() } label: { Image(systemName: showPassword ? "eye.slash" : "eye").frame(minWidth: 44, minHeight: 44) }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(showPassword ? "Hide password" : "Show password")
                }
            } header: { SectionTitle("Sign in") }
            if let error {
                Section {
                    Text(error).foregroundStyle(.red)
                    if needsVerification {
                        Button("Resend verification email") { path.append(.verify(email.trimmingCharacters(in: .whitespaces))) }
                    }
                }
            }
            Section {
                Button { Task { await signIn() } } label: {
                    HStack { Spacer(); Text(busy ? "Signing in…" : "Sign in").bold(); Spacer() }
                }
                .disabled(busy)
                .accessibilityIdentifier("login.submit")
                Button { path.append(.forgot) } label: {
                    Text("Forgot password?").font(.body).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                Button { path.append(.register) } label: {
                    Text("Create an account").font(.body).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
            } footer: {
                FootnoteText(verbatim: "Joined with Google? Google sign-in isn't in the iPhone app yet: use the website www.myenab.com, or set a password with “Forgot password?”.")
            }
            Section {
                WebLinkRow(title: "Privacy Policy", path: "/privacy", systemImage: "lock.doc")
                WebLinkRow(title: "Terms & community rules", path: "/terms", systemImage: "doc.text")
            }
        }
        .navigationTitle("Welcome")
        .navigationBarTitleDisplayMode(.inline)
        .onSubmit { Task { await signIn() } }
    }

    private func signIn() async {
        guard !busy else { return }
        guard !email.isEmpty, !password.isEmpty else {
            error = email.isEmpty ? "Enter your email address." : "Enter your password."
            return
        }
        busy = true; error = nil; needsVerification = false
        do {
            try await model.login(email: email, password: password)
        } catch {
            let msg = errorText(error)
            needsVerification = msg.localizedCaseInsensitiveContains("verify")
            self.error = (error as? APIError)?.status == 401 ? "That email and password don't match." : msg
            UIAccessibility.post(notification: .announcement, argument: self.error)
        }
        busy = false
    }
}

struct RegisterView: View {
    @Environment(AppModel.self) private var model
    @Binding var path: [AuthFlowView.AuthStep]
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var userType = "individual_disabled"
    @State private var organization = ""
    @State private var location = ""
    @State private var categories: Set<String> = []
    @State private var privacy = false
    @State private var terms = false
    @State private var busy = false
    @State private var errors: [String] = []

    private var valid: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && email.contains("@") && password.count >= 8 && privacy && terms
    }

    var body: some View {
        Form {
            Section("About you") {
                TextField("Full name", text: $name, prompt: Prompt.text("Full name")).textContentType(.name)
                TextField("Email", text: $email, prompt: Prompt.text("Email")).textContentType(.emailAddress).keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("Password (at least 8 characters)", text: $password, prompt: Prompt.text("Password (at least 8 characters)")).textContentType(.newPassword)
                Picker("I am", selection: $userType) { ForEach(Labels.userTypes) { Text($0.label).tag($0.key) } }
                if userType == "ngo" || userType == "service_provider" {
                    TextField("Organisation name", text: $organization, prompt: Prompt.text("Organisation name")).textContentType(.organizationName)
                }
                TextField("City or region (optional)", text: $location, prompt: Prompt.text("City or region (optional)")).textContentType(.addressCity)
            }
            Section {
                ForEach(Labels.disabilityCategories) { c in
                    Toggle(c.label, isOn: Binding(get: { categories.contains(c.key) },
                                                  set: { if $0 { categories.insert(c.key) } else { categories.remove(c.key) } }))
                }
            } header: { SectionTitle("Communities (optional)") } footer: { FootnoteText("Helps us suggest people and groups. You can change it later.") }
            Section {
                Toggle(isOn: $privacy) { Text("I have read and agree to the Privacy Policy regarding the processing of my personal data.") }
                WebLinkRow(title: "Read the Privacy Policy", path: "/privacy", systemImage: "lock.doc")
                Toggle(isOn: $terms) { Text("I agree to the Terms of Service and community rules.") }
                WebLinkRow(title: "Read the Terms of Service", path: "/terms", systemImage: "doc.text")
            }
            if !errors.isEmpty {
                Section { ForEach(errors, id: \.self) { Text($0).foregroundStyle(.red) } }
            }
            Section {
                Button { Task { await register() } } label: {
                    HStack { Spacer(); Text(busy ? "Creating account…" : "Create account").bold(); Spacer() }
                }
                .disabled(busy || !valid)
            }
        }
        .navigationTitle("Create an account")
    }

    private func register() async {
        busy = true; errors = []
        do {
            let r = try await model.api.register(RegisterRequest(
                email: email.trimmingCharacters(in: .whitespaces), password: password,
                name: name.trimmingCharacters(in: .whitespaces), userType: userType,
                organizationName: organization.isEmpty ? nil : organization,
                disabilityCategories: Labels.disabilityCategories.map(\.key).filter { categories.contains($0) },
                location: location.isEmpty ? nil : location, privacyConsent: privacy, tosConsent: terms))
            if r.requiresVerification {
                path.append(.verify(email.trimmingCharacters(in: .whitespaces)))
            } else {
                try await model.login(email: email, password: password)
            }
        } catch let e as APIError {
            errors = e.allMessages
        } catch { errors = [errorText(error)] }
        UIAccessibility.post(notification: .announcement, argument: errors.first)
        busy = false
    }
}

struct VerifyPendingView: View {
    @Environment(AppModel.self) private var model
    let email: String
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        Form {
            Section {
                Label("Check your email", systemImage: "envelope.badge").font(.title3.bold())
                Text("We sent a verification link to \(email). Open it to activate your account, then come back and sign in.")
            }
            if let message { Text(message) }
            Button(busy ? "Sending…" : "Resend verification email") {
                Task {
                    busy = true
                    do { _ = try await model.api.resendVerification(email: email); message = "Sent. It can take a few minutes; check spam too." }
                    catch { message = errorText(error) }
                    busy = false
                }
            }
            .disabled(busy)
        }
        .navigationTitle("Verify your email")
    }
}

struct ForgotPasswordView: View {
    @Environment(AppModel.self) private var model
    @State private var email = ""
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        Form {
            Section {
                TextField("Email", text: $email, prompt: Prompt.text("Email")).textContentType(.emailAddress).keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            } footer: { FootnoteText("We'll email you a link to choose a new password.") }
            if let message { Text(message) }
            Button(busy ? "Sending…" : "Send reset link") {
                Task {
                    busy = true
                    do { _ = try await model.api.forgotPassword(email: email.trimmingCharacters(in: .whitespaces)); message = "If an account exists for that email, a reset link is on its way." }
                    catch { message = errorText(error) }
                    busy = false
                }
            }
            .disabled(busy || !email.contains("@"))
        }
        .navigationTitle("Reset password")
    }
}
