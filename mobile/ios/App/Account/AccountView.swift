import StoreKit
import SwiftUI

/// "Account and Support Pass": sign in with an e-mail code, see the pass, sign out, delete the account.
struct AccountView: View {
    @Environment(Account.self) private var account
    @State private var asking = false
    @State private var goesOn = false
    @State private var managing = false

    var body: some View {
        Form {
            if let user = account.user { signedIn(user) } else { SignInSections() }
            Section {
                LegalLinks()
            }
        }
        .navigationTitle("Account")
        .navigationBarTitleDisplayMode(.inline)
        .task { await account.refresh() }
        .alert("Your account is deleted", isPresented: $goesOn) {
            Button("Manage subscriptions") { managing = true }
            Button("Later", role: .cancel) {}
        } message: {
            Text("Your subscription with Apple goes on until you cancel it. Only you can do that.")
        }
        .manageSubscriptionsSheet(isPresented: $managing)
    }

    @ViewBuilder
    private func signedIn(_ user: ByPhilAPI.User) -> some View {
        Section {
            LabeledContent("Signed in as") { Text(verbatim: user.email) }
            NavigationLink { PassView() } label: {
                LabeledContent("Support Pass") { if user.hasPass { Text("Active") } else { Text("Not active") } }
            }
            .accessibilityIdentifier("account-pass")
        }
        Section {
            Button("Sign out") { Task { await account.signOut() } }
                .disabled(account.busy)
        } footer: {
            Text("What you saved stays on this device.")
        }
        Section {
            Button("Delete account…", role: .destructive) { asking = true }
                .disabled(account.busy)
                .accessibilityIdentifier("delete-account")
                .confirmationDialog("Your account, your pass and your cloud storage are deleted for good. What you saved stays on this device.",
                                    isPresented: $asking, titleVisibility: .visible) {
                    Button("Delete account", role: .destructive) {
                        Task { if await account.delete() == .subscriptionGoesOn { goesOn = true } }
                    }
                    Button("Cancel", role: .cancel) {}
                }
        } footer: {
            AccountProblem()
        }
    }
}

/// The two steps of signing in: the address, then the code.
struct SignInSections: View {
    @Environment(Account.self) private var account

    var body: some View {
        @Bindable var account = account
        if account.otpId == nil {
            Section {
                TextField("E-mail address", text: $account.email)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("sign-in-email")
                    .onSubmit { Task { await account.sendCode() } }
                Button("Send me a code") { Task { await account.sendCode() } }
                    .disabled(account.busy || account.email.isEmpty)
            } header: {
                Text("Sign in")
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    AccountProblem()
                    Text("No password: you get a code by e-mail. An account is only needed for the Support Pass.")
                }
            }
        } else {
            Section {
                TextField("Code", text: $account.code)
                    .textContentType(.oneTimeCode)
                    .keyboardType(.numberPad)
                    .accessibilityIdentifier("sign-in-code")
                Button("Sign in") { Task { await account.confirm() } }
                    .disabled(account.busy || account.code.isEmpty)
                Button("Use another address") { account.startOver() }
            } header: {
                Text("The code from your e-mail")
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    AccountProblem()
                    Text("Sent to \(account.email).")
                }
            }
        }
    }
}

struct AccountProblem: View {
    @Environment(Account.self) private var account

    var body: some View {
        if let problem = account.problem {
            Group {
                switch problem {
                case .badEmail: Text("Enter your e-mail address.")
                case .wrongCode: Text("This code does not fit. Check it or ask for a new one.")
                case .tooMany: Text("Too many attempts. Please wait a bit.")
                case .offline: Text("No answer from byPhil. Check your connection.")
                case .expired: Text("Your sign-in has ended. Please sign in again.")
                case .other(let status): Text("That did not work (error \(String(status))).")
                }
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(KaivoTokens.dangerText)
        }
    }
}

struct LegalLinks: View {
    var body: some View {
        // Apple's standard licence agreement applies to the app
        if let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/") { Link("Terms of use", destination: terms) }
        if let privacy = URL(string: "https://kaivo.byphil.eu/privacy.html") { Link("Privacy policy", destination: privacy) }
    }
}
