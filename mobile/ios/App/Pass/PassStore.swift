import Foundation
import Observation
import StoreKit

/// The Support Pass as the App Store sells it. A purchase names the signed-in account; its signed transaction goes to
/// byPhil, which unlocks the account, and is finished only once the service has answered for good. What could not be
/// handed over comes back with the next start.
@MainActor
@Observable
final class PassStore {
    static let productIDs = ["eu.byphil.kaivo.pass.monthly", "eu.byphil.kaivo.pass.yearly"]

    enum Notice: Equatable { case waiting, later, otherAccount, testOnly, refused, nothingToRestore, signInFirst, restored }

    private(set) var products: [Product] = []
    private(set) var loading = false
    private(set) var busy = false
    var notice: Notice?

    @ObservationIgnored private let account: Account
    @ObservationIgnored private var updates: Task<Void, Never>?

    init(account: Account) { self.account = account }

    deinit { updates?.cancel() }

    /// From the start of the app on: renewals, purchases approved later and what was left unfinished.
    func start() {
        guard updates == nil else { return }
        updates = Task { [weak self] in
            for await result in Transaction.updates { await self?.take(result) }
        }
        Task { await finishOpen() }
    }

    func finishOpen() async {
        for await result in Transaction.unfinished { await take(result) }
    }

    func load() async {
        guard products.isEmpty, !loading else { return }
        loading = true
        defer { loading = false }
        let found = (try? await Product.products(for: PassStore.productIDs)) ?? []
        products = found.sorted { $0.price < $1.price }
    }

    func buy(_ product: Product) async {
        guard let user = account.user, let token = AccountToken.uuid(for: user.id) else { notice = .signInFirst; return }
        guard !busy else { return }
        busy = true
        defer { busy = false }
        notice = nil
        do {
            switch try await product.purchase(options: [.appAccountToken(token)]) {
            case .success(let result): await take(result)
            case .pending: notice = .waiting
            case .userCancelled: break
            @unknown default: break
            }
        } catch { notice = .later }
    }

    func restore() async {
        guard account.signedIn else { notice = .signInFirst; return }
        guard !busy else { return }
        busy = true
        defer { busy = false }
        notice = nil
        try? await AppStore.sync()
        var found = false
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result, PassStore.productIDs.contains(transaction.productID) else { continue }
            found = true
            await take(result)
        }
        if !found { notice = .nothingToRestore } else if notice == nil { notice = .restored }
    }

    /// What the service's answer means for a transaction: finished (it will not come again) or kept for later.
    nonisolated static func settle(_ error: Error) -> (finish: Bool, notice: Notice) {
        guard let no = error as? ByPhilAPI.Refused else { return (false, .later) }
        switch (no.status, no.code) {
        case (409, _): return (false, .otherAccount)   // kept: it fits once that account signs in
        case (403, _): return (true, .testOnly)
        case (400, "not_the_pass"): return (true, .refused)
        default: return (false, .later)                // 401, a service not yet there (404), 5xx, 429: it comes back
        }
    }

    func take(_ result: VerificationResult<Transaction>) async {
        guard case .verified(let transaction) = result, PassStore.productIDs.contains(transaction.productID) else { return }
        guard let session = account.session else { notice = .signInFirst; return }
        do {
            account.took(try await account.api.claim(transaction: result.jwsRepresentation, token: session.token))
            await transaction.finish()
        } catch {
            let said = PassStore.settle(error)
            if said.finish { await transaction.finish() }
            notice = said.notice
        }
    }
}
