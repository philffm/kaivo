import XCTest
@testable import Kaivo

/// byPhil's service stood in for: answers by path, and what was asked is kept.
final class FakeByPhil: URLProtocol, @unchecked Sendable {
    struct Asked { let method: String; let path: String; let query: String; let headers: [String: String]; let body: Data }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var answers: [String: (Int, String)] = [:]
    nonisolated(unsafe) private static var files: [String: Data] = [:]
    nonisolated(unsafe) private(set) static var asked: [Asked] = []
    nonisolated(unsafe) static var offline = false

    static func reset() { lock.withLock { answers = [:]; files = [:]; asked = []; offline = false } }
    static func answer(_ path: String, _ status: Int = 200, _ json: String) { lock.withLock { answers[path] = (status, json) } }
    static var stored: [String: Data] { lock.withLock { files } }
    static func move(from old: String, to new: String) {
        lock.withLock { files = Dictionary(uniqueKeysWithValues: files.map { ($0.key.replacingOccurrences(of: old, with: new), $0.value) }) }
    }

    static var session: URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeByPhil.self]
        return URLSession(configuration: configuration)
    }

    static func token(ends: Date) -> String {
        let claims = Data(#"{"exp":\#(Int(ends.timeIntervalSince1970))}"#.utf8).base64EncodedString().replacingOccurrences(of: "=", with: "")
        return "eyJ.\(claims).sig"
    }

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "byphil.test" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!, path = url.path, method = request.httpMethod ?? "GET"
        var body = request.httpBody ?? Data()
        if body.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 65_536)
            while stream.hasBytesAvailable {
                let n = stream.read(&buffer, maxLength: buffer.count)
                if n <= 0 { break }
                body.append(contentsOf: buffer[0..<n])
            }
            stream.close()
        }
        let headers = request.allHTTPHeaderFields ?? [:]
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value ?? ""
        let result: (Int, Data, [String: String])? = FakeByPhil.lock.withLock {
            FakeByPhil.asked.append(Asked(method: method, path: path, query: query, headers: headers, body: body))
            if FakeByPhil.offline { return nil }
            if let given = FakeByPhil.answers[path] { return (given.0, Data(given.1.utf8), [:]) }
            return FakeByPhil.cloud(method: method, path: path, query: query, headers: headers, body: body)
        }
        guard let (status, data, extra) = result else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: extra)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    /// The cloud routes as byphilapi answers them (src/routes/cloud.js).
    private static func cloud(method: String, path: String, query: String, headers: [String: String], body: Data) -> (Int, Data, [String: String]) {
        func json(_ object: Any, _ status: Int = 200) -> (Int, Data, [String: String]) { (status, try! JSONSerialization.data(withJSONObject: object), [:]) }
        guard path.hasPrefix("/v1/cloud") else { return json(["success": false], 404) }
        guard headers["authorization"] ?? headers["Authorization"] == "Bearer session" else { return json(["success": false], 401) }
        if path == "/v1/cloud" && method == "DELETE" {
            guard String(decoding: body, as: UTF8.self).contains("\"DELETE\"") else { return json(["success": false], 400) }
            let count = files.count
            files = [:]
            return json(["success": true, "removed": count])
        }
        if path == "/v1/cloud" { return json(["success": true, "available": true, "pass": true, "files": files.count]) }
        if path == "/v1/cloud/list" {
            let prefix = query.isEmpty ? "" : query + "/"
            let list = files.filter { $0.key.hasPrefix(prefix) && !$0.key.dropFirst(prefix.count).contains("/") }
                .map { ["path": $0.key, "etag": "e\($0.value.hashValue)", "size": $0.value.count] as [String: Any] }
            return json(["success": true, "files": list])
        }
        if path == "/v1/cloud/files" && method == "PUT" {
            // several files in one request: 4 bytes (length of the list) | the list as JSON | the bytes in its order
            let all = [UInt8](body), length = all.prefix(4).reduce(0) { $0 << 8 | Int($1) }
            guard all.count >= 4 + length, let list = (try? JSONSerialization.jsonObject(with: Data(all[4..<4 + length]))) as? [[String: Any]] else { return json(["success": false], 400) }
            var at = 4 + length
            let done: [[String: Any]] = list.map { file in
                let name = file["path"] as? String ?? "", size = file["size"] as? Int ?? 0
                let data = Data(all[at..<at + size])
                at += size
                files[name] = data
                return ["path": name, "status": "ok", "etag": "e\(data.hashValue)"]
            }
            return json(["success": true, "files": done])
        }
        if path == "/v1/cloud/files" {
            let asked = ((try? JSONSerialization.jsonObject(with: body)) as? [String: [String]])?["paths"] ?? []
            var bytes = Data()
            let list: [[String: Any]] = asked.map { name in
                guard let data = files[name] else { return ["path": name, "status": "gone"] }
                bytes.append(data)
                return ["path": name, "status": "ok", "etag": "e\(data.hashValue)", "size": data.count]
            }
            let head = try! JSONSerialization.data(withJSONObject: list)
            var answer = Data([24, 16, 8, 0].map { UInt8((head.count >> $0) & 255) })
            answer.append(head)
            answer.append(bytes)
            return (200, answer, [:])
        }
        switch method {
        case "GET":
            guard let data = files[query] else { return json(["success": false], 404) }
            return (200, data, ["ETag": "\"e\(data.hashValue)\""])
        case "PUT":
            files[query] = body
            return json(["success": true, "etag": "e\(body.hashValue)"])
        default:
            return json(["success": true, "removed": files.removeValue(forKey: query) != nil])
        }
    }
}

/// Signing in with a code, keeping the session, the pass and deleting the account.
@MainActor
final class AccountTests: XCTestCase {
    private var vault = SyncVault(scope: "test-account")
    private let user = #"{"id":"abcdefghij12345","email":"a@example.org","subscription_status":"free"}"#

    override func setUp() {
        FakeByPhil.reset()
        vault = SyncVault(scope: "test-account-" + UUID().uuidString)
    }
    override func tearDown() { try? vault.write("session", nil); try? vault.write("owner", nil) }

    private func account() -> Account { Account(api: ByPhilAPI(base: URL(string: "https://byphil.test")!, session: FakeByPhil.session), vault: vault) }

    private func signedIn(ends: Date = .now + 30 * 86_400) async -> Account {
        FakeByPhil.answer("/v1/auth/request-otp", 200, #"{"success":true,"otpId":"o1"}"#)
        FakeByPhil.answer("/v1/auth/verify-otp", 200, #"{"success":true,"token":"\#(FakeByPhil.token(ends: ends))","record":\#(user)}"#)
        let account = account()
        account.email = " A@Example.org "
        await account.sendCode()
        account.code = "12 34"
        await account.confirm()
        return account
    }

    func testTheAccountTokenIsTheServers() {
        // the same example as byphilapi/test/apple.test.js
        XCTAssertEqual(AccountToken.uuid(for: "abcdefghij12345")?.uuidString.lowercased(), "a15bca5e-000d-869e-a8c6-3fb6ba12a945")
        XCTAssertNotNil(AccountToken.uuid(for: "000000000000000"))
        XCTAssertNotNil(AccountToken.uuid(for: "zzzzzzzzzzzzzzz"))
        XCTAssertNil(AccountToken.uuid(for: "short"))
        XCTAssertNil(AccountToken.uuid(for: "ABCDEFGHIJ12345"))
    }

    func testSignInKeepsTheSessionInTheKeychain() async {
        let account = await signedIn()
        XCTAssertEqual(account.user?.email, "a@example.org")
        XCTAssertFalse(account.hasPass)
        XCTAssertEqual(Account.stored(in: vault)?.user.id, "abcdefghij12345")
        let asked = FakeByPhil.asked.map { String(decoding: $0.body, as: UTF8.self) }
        XCTAssertTrue(asked[0].contains("a@example.org") && asked[1].contains("1234"))
        XCTAssertTrue(self.account().signedIn, "another start finds it")
    }

    func testAWrongCodeAndNoNetworkSayWhich() async {
        FakeByPhil.answer("/v1/auth/request-otp", 200, #"{"success":true,"otpId":"o1"}"#)
        FakeByPhil.answer("/v1/auth/verify-otp", 401, #"{"success":false}"#)
        let account = account()
        account.email = "a@example.org"
        await account.sendCode()
        account.code = "0000"
        await account.confirm()
        XCTAssertEqual(account.problem, .wrongCode)
        XCTAssertFalse(account.signedIn)
        FakeByPhil.offline = true
        await account.confirm()
        XCTAssertEqual(account.problem, .offline)
    }

    func testRefreshReadsThePassAndOnlyA401SignsOut() async {
        let account = await signedIn()
        FakeByPhil.answer("/v1/auth/me", 200, #"{"success":true,"record":{"id":"abcdefghij12345","email":"a@example.org","subscription_status":"active"}}"#)
        await account.refresh()
        XCTAssertTrue(account.hasPass)
        FakeByPhil.offline = true
        await account.refresh()
        XCTAssertTrue(account.signedIn && account.hasPass, "without a network everything stays")
        FakeByPhil.offline = false
        FakeByPhil.answer("/v1/auth/me", 500, "{}")
        await account.refresh()
        XCTAssertTrue(account.signedIn)
        var left = 0
        account.leaving = { left += 1 }
        FakeByPhil.answer("/v1/auth/me", 401, "{}")
        await account.refresh()
        XCTAssertFalse(account.signedIn)
        XCTAssertEqual(left, 0, "a sign-in that ran out keeps the library")
        XCTAssertEqual(account.problem, .expired)
        XCTAssertNil(Account.stored(in: vault))
        account.email = "a@example.org"
        await account.sendCode()
        account.code = "1234"
        await account.confirm()
        XCTAssertEqual(left, 0, "the same account carries on")
        await account.refresh()   // /v1/auth/me still answers 401
        FakeByPhil.answer("/v1/auth/verify-otp", 200, #"{"success":true,"token":"\#(FakeByPhil.token(ends: .now + 86_400 * 30))","record":{"id":"zzzzzzzzzzzzzzz","email":"b@example.org"}}"#)
        account.email = "b@example.org"
        await account.sendCode()
        account.code = "1234"
        await account.confirm()
        XCTAssertEqual(left, 1, "another account takes nothing over")
        await account.signOut()
        XCTAssertEqual(left, 2)
    }

    func testASessionCloseToItsEndIsRenewed() async {
        let account = await signedIn(ends: .now + 2 * 86_400)
        let fresh = FakeByPhil.token(ends: .now + 30 * 86_400)
        FakeByPhil.answer("/v1/auth/refresh", 200, #"{"success":true,"token":"\#(fresh)","record":\#(user)}"#)
        FakeByPhil.answer("/v1/auth/me", 200, #"{"success":true,"record":\#(user)}"#)
        await account.refresh()
        XCTAssertEqual(account.session?.token, fresh)
    }

    func testDeletingTheAccountSaysWhenAppleGoesOn() async {
        let account = await signedIn()
        FakeByPhil.answer("/v1/auth/delete-account", 502, "{}")
        let failed = await account.delete()
        XCTAssertEqual(failed, .failed)
        XCTAssertTrue(account.signedIn, "the account was kept")
        FakeByPhil.answer("/v1/auth/delete-account", 200, #"{"success":true,"apple_subscription_active":true}"#)
        let gone = await account.delete()
        XCTAssertEqual(gone, .subscriptionGoesOn)
        XCTAssertFalse(account.signedIn)
        XCTAssertTrue(String(decoding: FakeByPhil.asked.last!.body, as: UTF8.self).contains("DELETE"))
    }

    func testSignInWithAppleAndAFreshConfirmationBeforeDeleting() async {
        FakeByPhil.answer("/v1/auth/apple", 200, #"{"success":true,"token":"\#(FakeByPhil.token(ends: .now + 90 * 86_400))","record":\#(user)}"#)
        let account = account()
        let nonce = AppleSignIn.newNonce()
        XCTAssertEqual(nonce.count, 64)
        XCTAssertEqual(AppleSignIn.hashed("abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        await account.signInWithApple(identityToken: "from-apple", nonce: nonce)
        XCTAssertEqual(account.session?.apple, true)
        let sent = String(decoding: FakeByPhil.asked.last!.body, as: UTF8.self)
        XCTAssertTrue(sent.contains("from-apple") && sent.contains(nonce))
        FakeByPhil.answer("/v1/auth/delete-account", 200, #"{"success":true}"#)
        let stopped = await account.delete(confirm: { nil })
        XCTAssertEqual(stopped, .failed)
        XCTAssertTrue(account.signedIn, "without the confirmation nothing is deleted")
        let gone = await account.delete(confirm: { "apple-code" })
        XCTAssertEqual(gone, .done)
        XCTAssertTrue(String(decoding: FakeByPhil.asked.last!.body, as: UTF8.self).contains("apple-code"))
        FakeByPhil.answer("/v1/auth/apple", 400, #"{"success":false,"code":"no_email"}"#)
        await account.signInWithApple(identityToken: "t", nonce: nonce)
        XCTAssertEqual(account.problem, .appleNoEmail)
    }

    func testTheAccountOfSafariIsOfferedAndTakenOnlyWithATap() async {
        var connection = ModelConnection(mode: "cloud", service: "cloud", name: "byPhil Cloud", format: "openai", url: "https://byphil.test/chat", model: "m",
                                         key: FakeByPhil.token(ends: .now + 86_400))
        let account = Account(api: ByPhilAPI(base: URL(string: "https://byphil.test")!, session: FakeByPhil.session), vault: vault, safari: { connection })
        FakeByPhil.answer("/v1/auth/me", 200, #"{"success":true,"record":\#(user)}"#)
        await account.lookAtSafari()
        XCTAssertEqual(account.fromSafari?.user.email, "a@example.org")
        XCTAssertFalse(account.signedIn, "offered, not taken")
        await account.continueFromSafari()
        XCTAssertEqual(account.session?.token, connection.key)
        await account.signOut()
        FakeByPhil.answer("/v1/auth/me", 401, "{}")
        await account.lookAtSafari()
        XCTAssertNil(account.fromSafari, "a session the service refuses is not offered")
        for key in [FakeByPhil.token(ends: .now - 10), "aish_license_key", ""] {
            connection.key = key
            await account.lookAtSafari()
            XCTAssertNil(account.fromSafari)
        }
        connection.mode = "own"
        connection.key = FakeByPhil.token(ends: .now + 86_400)
        await account.lookAtSafari()
        XCTAssertNil(account.fromSafari, "a key of one's own is never sent to byPhil")
    }

    func testWhatATransactionDoesAfterTheAnswer() {
        XCTAssertEqual(PassStore.settle(ByPhilAPI.Offline()).finish, false)
        XCTAssertEqual(PassStore.settle(ByPhilAPI.Refused(status: 500, code: "")).finish, false)
        XCTAssertEqual(PassStore.settle(ByPhilAPI.Refused(status: 404, code: "")).finish, false, "a service not yet deployed")
        XCTAssertEqual(PassStore.settle(ByPhilAPI.Refused(status: 401, code: "")).finish, false)
        XCTAssertEqual(PassStore.settle(ByPhilAPI.Refused(status: 409, code: "other_account")).notice, .otherAccount)
        XCTAssertEqual(PassStore.settle(ByPhilAPI.Refused(status: 409, code: "other_account")).finish, false)
        XCTAssertEqual(PassStore.settle(ByPhilAPI.Refused(status: 403, code: "sandbox_not_a_tester")).finish, true)
        XCTAssertEqual(PassStore.settle(ByPhilAPI.Refused(status: 400, code: "invalid_signature")).finish, false)
    }

    func testThePassAnswersSummariesOnlyWhereNothingElseIsSetUp() {
        var session = Account.Session(token: "t", user: .init(id: "abcdefghij12345", email: "a@example.org", subscription_status: "free"))
        XCTAssertNil(ModelEndpoint.account(session))
        session.user.subscription_status = "active"
        let pass = ModelEndpoint.account(session)
        XCTAssertEqual(pass?.headers["Authorization"], "Bearer t")
        let own = ModelEndpoint.own(ModelServer(address: "box.local:1234", model: "m"))
        XCTAssertEqual(ModelEndpoint.choose(safari: nil, own: nil, preferOwn: false, account: pass), pass)
        XCTAssertEqual(ModelEndpoint.choose(safari: nil, own: own, preferOwn: false, account: pass), own, "a server of one's own keeps the text at home")
    }

    func testACloudLibraryIsMadeFromThePhoneAndJoinedByAnother() async throws {
        let network = URLSessionConfiguration.ephemeral
        network.protocolClasses = [FakeByPhil.self]
        var folders: [URL] = [], vaults: [SyncVault] = []
        defer {
            for folder in folders { try? FileManager.default.removeItem(at: folder) }
            for vault in vaults { try? vault.write("sync:secrets", nil) }
        }
        func phone(session: String = "session") throws -> LibrarySync {
            let folder = FileManager.default.temporaryDirectory.appending(path: "cloud-" + UUID().uuidString)
            let vault = SyncVault(scope: "tests-cloud-" + UUID().uuidString)
            folders.append(folder); vaults.append(vault)
            return try LibrarySync(folder: folder, vault: vault, network: network, session: { session }, cloudAPI: URL(string: "https://byphil.test")!)
        }
        let first = try phone()
        let before = try await first.cloudHasLibrary()
        XCTAssertFalse(before)
        let words = try await first.suggestWords()
        XCTAssertEqual(words.split(separator: " ").count, 6)
        // three articles saved on this phone: enough for the other one to get them in one request
        _ = try await first.host.run("""
            const at = '2026-12-01T10:00:00Z', ids = ['p1', 'p2', 'p3'];
            await storage.set({ 'local:articles:index': ids.map((id) => ({ id, url: 'https://example.org/' + id, title: 'Saved ' + id, timestamp: at })),
                ...Object.fromEntries(ids.map((id) => ['local:articles:rec:' + id, { id, url: 'https://example.org/' + id, title: 'Saved ' + id, timestamp: at, content: '<p>Words of ' + id + '</p>' }])) });
            return true;
            """)
        try await first.connectCloud(words: words, account: "abcdefghij12345", new: true)
        let run = try await first.run()
        XCTAssertEqual(run.errors, [])
        XCTAssertTrue(FakeByPhil.asked.contains { $0.method == "PUT" && $0.path == "/v1/cloud/files" }, "records go out in bundles")
        XCTAssertFalse(FakeByPhil.asked.contains { $0.method == "PUT" && $0.path == "/v1/cloud/file" && $0.query.contains("/r/") })
        let state = try await first.state()
        XCTAssertEqual(state?.service, "cloud")
        XCTAssertEqual(state?.writesBack, true, "a library made here is written from the start")
        XCTAssertNotNil(FakeByPhil.stored["kaivo-sync/meta.json"])

        let second = try phone()
        let there = try await second.cloudHasLibrary()
        XCTAssertTrue(there)
        do { try await second.connectCloud(words: "orbit lemon tunnel river candle forest", account: "abcdefghij12345", new: false); XCTFail("wrong words") } catch {
            XCTAssertEqual(SyncModel.Problem(error), .wrongWords)
        }
        try await second.connectCloud(words: words, account: "abcdefghij12345", new: false)
        let before2 = FakeByPhil.asked.count
        let fetched = try await second.run()
        XCTAssertEqual(fetched.errors, [])
        let asked = FakeByPhil.asked.dropFirst(before2)
        XCTAssertTrue(asked.contains { $0.method == "POST" && $0.path == "/v1/cloud/files" }, "records come in bundles")
        XCTAssertFalse(asked.contains { $0.method == "GET" && $0.path == "/v1/cloud/file" && $0.query.contains("/r/") })
        XCTAssertEqual(fetched.pulled, 3)
        let joined = try await second.state()
        XCTAssertEqual(joined?.writesBack, false, "a joined library is only fetched from at first")

        // the same library as a build from before the rename left it: found, joined, and no second one made beside it
        FakeByPhil.move(from: "kaivo-sync/", to: "aish-sync/")
        let third = try phone()
        let old = try await third.cloudHasLibrary()
        XCTAssertTrue(old)
        do { try await third.connectCloud(words: try await third.suggestWords(), account: "abcdefghij12345", new: true); XCTFail("a second library") } catch {}
        try await third.connectCloud(words: words, account: "abcdefghij12345", new: false)
        XCTAssertFalse(FakeByPhil.stored.keys.contains { $0.hasPrefix("kaivo-sync/") })

        // starting over: everything in the cloud goes, the library is left, and there is room for a new one
        try await third.deleteCloud()
        XCTAssertTrue(FakeByPhil.stored.isEmpty)
        let left = try await third.state()
        XCTAssertNil(left)
        let still = try await third.cloudHasLibrary()
        XCTAssertFalse(still)

        let stranger = try phone(session: "")
        do { _ = try await stranger.cloudHasLibrary(); XCTFail("signed out") } catch {
            XCTAssertEqual(SyncModel.Problem(error), .signIn)
        }
    }
}
