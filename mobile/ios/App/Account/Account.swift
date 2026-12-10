import Foundation
import Observation

/// The byPhil account signed in in the app. The session is kept in the Keychain, on this device only; the sync of a
/// cloud library and the summaries of the Support Pass read it from there.
@MainActor
@Observable
final class Account {
    struct Session: Codable, Equatable, Sendable {
        var token: String
        var user: ByPhilAPI.User
        /// Signed in with Apple: confirmed with Apple once more before the account is deleted.
        var apple: Bool?
    }

    enum Problem: Equatable {
        case badEmail, wrongCode, tooMany, offline, expired, other(Int)
        /// Sign in with Apple: no address was shared, or it did not work.
        case appleNoEmail, apple
    }

    private(set) var session: Session?
    /// The number of the code that is on its way; nil before one was asked for.
    private(set) var otpId: String?
    private(set) var busy = false
    var email = ""
    var code = ""
    var problem: Problem?
    /// Told when the reader signs out, deletes the account or another one signs in: what belongs to it is let go. A
    /// sign-in that merely ran out keeps everything, so that signing in again carries on.
    @ObservationIgnored var leaving: (() async -> Void)?

    /// The account Kaivou in Safari is signed in to, offered for one tap while the app is signed out.
    private(set) var fromSafari: Session?

    let api: ByPhilAPI
    @ObservationIgnored private let safari: () -> ModelConnection?
    @ObservationIgnored private let vault: SyncVault
    private static let key = "session"

    init(api: ByPhilAPI = ByPhilAPI(), vault: SyncVault = Account.vault, safari: @escaping () -> ModelConnection? = { SafariModel.load() }) {
        self.api = api
        self.vault = vault
        self.safari = safari
        session = Account.stored(in: vault)
    }

    nonisolated static var vault: SyncVault { SyncVault(scope: "account") }

    /// The session as kept, for what runs without this object (a refresh in the background, a summary).
    nonisolated static func stored(in vault: SyncVault = Account.vault) -> Session? {
        guard let text = try? vault.read("session") else { return nil }
        return try? JSONDecoder().decode(Session.self, from: Data(text.utf8))
    }

    var user: ByPhilAPI.User? { session?.user }
    var signedIn: Bool { session != nil }
    var hasPass: Bool { session?.user.hasPass == true }

    /// Whose library this device holds, remembered beyond a sign-in that ran out.
    private static let owner = "owner"

    /// A session that has just been made. Another account than before takes nothing over.
    private func arrive(_ session: Session) async {
        if let before = try? vault.read(Account.owner), before != session.user.id { await leaving?() }
        try? vault.write(Account.owner, session.user.id)
        keep(session)
    }

    private func keep(_ session: Session?) {
        self.session = session
        let text = session.flatMap { try? JSONEncoder().encode($0) }.map { String(decoding: $0, as: UTF8.self) }
        try? vault.write(Account.key, text)
    }

    private func said(_ error: Error, verifying: Bool = false) -> Problem {
        guard let no = error as? ByPhilAPI.Refused else { return .offline }
        if no.status == 429 { return .tooMany }
        if verifying && (no.status == 400 || no.status == 401) { return .wrongCode }
        return no.status == 400 ? .badEmail : .other(no.status)
    }

    func sendCode() async {
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard address.contains("@"), address.contains(".") else { problem = .badEmail; return }
        guard !busy else { return }
        busy = true
        defer { busy = false }
        problem = nil
        do {
            otpId = try await api.requestCode(email: address)
            code = ""
        } catch { problem = said(error) }
    }

    func confirm() async {
        let digits = code.filter(\.isNumber)
        guard let otpId, !digits.isEmpty, !busy else { return }
        busy = true
        defer { busy = false }
        problem = nil
        do {
            let signed = try await api.verify(otpId: otpId, code: digits)
            await arrive(Session(token: signed.token, user: signed.record))
            self.otpId = nil
            code = ""
        } catch { problem = said(error, verifying: true) }
    }

    /// Apple's answer to the button: its identity token and the value the request was tied to.
    func signInWithApple(identityToken: String, nonce: String) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        problem = nil
        do {
            let signed = try await api.apple(identityToken: identityToken, nonce: nonce)
            await arrive(Session(token: signed.token, user: signed.record, apple: true))
            otpId = nil
            code = ""
        } catch let no as ByPhilAPI.Refused where no.code == "no_email" {
            problem = .appleNoEmail
        } catch let no as ByPhilAPI.Refused {
            problem = no.status == 429 ? .tooMany : .apple
        } catch { problem = .offline }
    }

    func appleStopped() { problem = .apple }

    /// Safari hands the app the session it asks byPhil Cloud with (bg/nativeLibrary.js). Where that is a sign-in that
    /// still holds, it is offered; nothing is taken over without the tap.
    func lookAtSafari(now: Date = .now) async {
        guard session == nil, let connection = safari(), connection.mode == "cloud",
              let end = Account.end(of: connection.key), end > now, let user = try? await api.me(token: connection.key) else {
            fromSafari = nil
            return
        }
        fromSafari = Session(token: connection.key, user: user)
    }

    func continueFromSafari() async {
        guard let offered = fromSafari, session == nil else { return }
        problem = nil
        await arrive(offered)
        fromSafari = nil
        otpId = nil
    }

    func startOver() {
        otpId = nil
        code = ""
        problem = nil
    }

    /// When the app comes up: a session close to its end is swapped for a fresh one, and the pass is looked at again.
    /// Only the service saying that the session is over signs out; without a network everything stays.
    func refresh(now: Date = .now) async {
        guard var current = session else { return }
        do {
            if let end = Account.end(of: current.token), end.timeIntervalSince(now) < 7 * 86_400, end > now {
                let signed = try await api.refresh(token: current.token)
                current = Session(token: signed.token, user: signed.record, apple: current.apple)
                keep(current)
            }
            current.user = try await api.me(token: current.token)
            guard session?.token == current.token else { return }
            keep(current)
        } catch let no as ByPhilAPI.Refused where no.status == 401 {
            keep(nil)
            otpId = nil
            problem = .expired
        } catch {}
    }

    /// The account as the service described it after a purchase.
    func took(_ user: ByPhilAPI.User) {
        guard var current = session, current.user.id == user.id else { return }
        current.user = user
        keep(current)
    }

    func signOut() async {
        await forget()
        problem = nil
    }

    private func forget() async {
        await leaving?()
        try? vault.write(Account.owner, nil)
        keep(nil)
        otpId = nil
    }

    enum Deleted: Equatable { case done, subscriptionGoesOn, failed }

    /// `confirm`: asks Apple once more (an account that signs in with it); nil stops the deletion.
    func delete(confirm: () async -> String? = { await AppleSignIn.confirm() }) async -> Deleted {
        guard let current = session, !busy else { return .failed }
        busy = true
        defer { busy = false }
        problem = nil
        var appleCode: String?
        if current.apple == true {
            guard let code = await confirm() else { return .failed }
            appleCode = code
        }
        do {
            let goesOn = try await api.deleteAccount(token: current.token, appleCode: appleCode)
            CloudWords.forget(account: current.user.id)
            await forget()
            return goesOn ? .subscriptionGoesOn : .done
        } catch {
            problem = said(error)
            return .failed
        }
    }

    /// When a session (a signed token) ends, as it says itself.
    nonisolated static func end(of token: String) -> Date? {
        let parts = token.split(separator: ".")
        guard parts.count == 3 else { return nil }
        var text = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while text.count % 4 != 0 { text += "=" }
        struct Claims: Decodable { let exp: Double }
        guard let data = Data(base64Encoded: text), let claims = try? JSONDecoder().decode(Claims.self, from: data) else { return nil }
        return Date(timeIntervalSince1970: claims.exp)
    }
}
