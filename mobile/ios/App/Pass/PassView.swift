import StoreKit
import SwiftUI

/// The Support Pass: what it unlocks, what it costs, buy or restore it.
struct PassView: View {
    @Environment(Account.self) private var account
    @Environment(PassStore.self) private var pass
    @State private var managing = false

    var body: some View {
        Form {
            Section {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Summaries from byPhil Cloud").font(.headline)
                        Text("AI summaries without a key or server of your own.").font(.subheadline).foregroundStyle(.secondary)
                    }
                } icon: { Image(systemName: "text.alignleft") }
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "Kaivou Cloud").font(.headline)
                        Text("Your library on all your devices, encrypted before it leaves this one.").font(.subheadline).foregroundStyle(.secondary)
                    }
                } icon: { Image(systemName: "lock.icloud") }
            } header: {
                Text("With the Support Pass")
            }
            if account.hasPass {
                Section {
                    Label("Your Support Pass is active", systemImage: "checkmark.circle.fill")
                    Button("Manage subscriptions") { managing = true }
                } footer: {
                    Text("A pass bought on the web is managed there.")
                }
            } else if !account.signedIn {
                SignInSections()
            } else {
                offers
            }
            Section {
                Button("Restore purchases") { Task { await pass.restore() } }
                    .disabled(pass.busy || !account.signedIn)
                LegalLinks()
            } footer: {
                notice
            }
        }
        .navigationTitle("Support Pass")
        .navigationBarTitleDisplayMode(.inline)
        .manageSubscriptionsSheet(isPresented: $managing)
        .task { await pass.load(); await account.refresh() }
    }

    private var offers: some View {
        Section {
            if pass.products.isEmpty {
                if pass.loading { ProgressView() } else { Text("The App Store does not offer the pass right now.").foregroundStyle(.secondary) }
            }
            ForEach(pass.products, id: \.id) { product in
                Button { Task { await pass.buy(product) } } label: {
                    HStack {
                        Text(verbatim: product.displayName)
                        Spacer()
                        VStack(alignment: .trailing) {
                            Text(verbatim: product.displayPrice).fontWeight(.semibold)
                            period(product).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .disabled(pass.busy)
                .accessibilityIdentifier("buy-" + product.id)
            }
        } footer: {
            Text("The subscription renews by itself until you cancel it, at least a day before the period ends. It is charged to your Apple Account; cancel it in Settings → Apple Account → Subscriptions.")
        }
    }

    @ViewBuilder
    private func period(_ product: Product) -> some View {
        switch product.subscription?.subscriptionPeriod.unit {
        case .month: Text("per month")
        case .year: Text("per year")
        default: EmptyView()
        }
    }

    @ViewBuilder
    private var notice: some View {
        if let notice = pass.notice {
            Group {
                switch notice {
                case .waiting: Text("The purchase waits for an approval. The pass unlocks when it comes.")
                case .later: Text("byPhil could not be reached. Your purchase is kept and handed over at the next start.")
                case .otherAccount: Text("This purchase belongs to another account. Sign in with the account you bought it with.")
                case .testOnly: Text("Test purchases unlock the pass for test accounts only.")
                case .refused: Text("This purchase is not the Support Pass.")
                case .nothingToRestore: Text("There is no purchase to restore.")
                case .signInFirst: Text("Sign in first.")
                case .restored: Text("Your purchase is restored.")
                }
            }
            .font(.footnote.weight(.semibold))
        }
    }
}
