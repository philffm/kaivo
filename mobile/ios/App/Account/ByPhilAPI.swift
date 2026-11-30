import Foundation

/// byPhil's account service, as the extension uses it: sign-in with a code sent by e-mail (no password), the Support
/// Pass and the cloud. Nothing of the system goes along with a request: no cookies, no cache.
struct ByPhilAPI: Sendable {
    struct User: Codable, Equatable, Sendable {
        var id: String
        var email: String
        var subscription_status: String?

        var hasPass: Bool { subscription_status == "active" }
    }

    struct Signed: Decodable, Sendable {
        let token: String
        let record: User
    }

    struct Cloud: Decodable, Equatable, Sendable {
        let available: Bool
        let pass: Bool?
        let files: Int?
    }

    /// The service answered and said no.
    struct Refused: Error, Equatable, Sendable {
        let status: Int
        let code: String
    }

    /// No answer, or one that cannot be read.
    struct Offline: Error {}

    var base: URL
    var session: URLSession

    init(base: URL = ByPhilAPI.standard, session: URLSession = ByPhilAPI.plain) {
        self.base = base
        self.session = session
    }

    /// byPhil's own address; a debug build can be pointed at a test server (`-KaivoAPI http://localhost:3926`).
    static var standard: URL { LaunchOptions.api ?? URL(string: "https://api.byphil.eu")! }

    static let plain: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    private func send(_ path: String, method: String = "POST", body: [String: String]? = nil, token: String? = nil) async throws -> Data {
        var request = URLRequest(url: base.appending(path: path), timeoutInterval: 25)
        request.httpMethod = method
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(for: request) } catch { throw Offline() }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            struct Answer: Decodable { let code: String? }
            throw Refused(status: status, code: (try? JSONDecoder().decode(Answer.self, from: data))?.code ?? "")
        }
        return data
    }

    private func read<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value {
        do { return try JSONDecoder().decode(type, from: data) } catch { throw Offline() }
    }

    /// Sends the code; answers with the number that goes with it.
    func requestCode(email: String) async throws -> String {
        struct Answer: Decodable { let otpId: String }
        return try read(Answer.self, from: await send("v1/auth/request-otp", body: ["email": email])).otpId
    }

    func verify(otpId: String, code: String) async throws -> Signed {
        try read(Signed.self, from: await send("v1/auth/verify-otp", body: ["otpId": otpId, "code": code]))
    }

    /// Signs in with Apple's signed identity token; `nonce` is the value whose hash went into the request to Apple.
    func apple(identityToken: String, nonce: String) async throws -> Signed {
        try read(Signed.self, from: await send("v1/auth/apple", body: ["identity_token": identityToken, "nonce": nonce]))
    }

    func me(token: String) async throws -> User {
        struct Answer: Decodable { let record: User }
        return try read(Answer.self, from: await send("v1/auth/me", method: "GET", token: token)).record
    }

    /// A fresh session for one that is about to end.
    func refresh(token: String) async throws -> Signed {
        try read(Signed.self, from: await send("v1/auth/refresh", token: token))
    }

    /// true when a subscription bought with Apple goes on: only the buyer can end that one.
    /// `appleCode`: from a fresh confirmation, for an account that signs in with Apple.
    func deleteAccount(token: String, appleCode: String? = nil) async throws -> Bool {
        struct Answer: Decodable { let apple_subscription_active: Bool? }
        var body = ["confirmation": "DELETE"]
        if let appleCode { body["apple_authorization_code"] = appleCode }
        return try read(Answer.self, from: await send("v1/auth/delete-account", body: body, token: token)).apple_subscription_active ?? false
    }

    /// Hands over a signed App Store transaction; answers with the account as it is afterwards.
    func claim(transaction: String, token: String) async throws -> User {
        struct Answer: Decodable { let record: User }
        return try read(Answer.self, from: await send("v1/billing/apple/claim", body: ["transaction": transaction], token: token)).record
    }

    /// What the cloud holds for this account; a service without the cloud answers "not available".
    func cloud(token: String) async throws -> Cloud {
        do { return try read(Cloud.self, from: await send("v1/cloud", method: "GET", token: token)) } catch let no as Refused where no.status == 404 {
            return Cloud(available: false, pass: false, files: 0)
        }
    }
}
