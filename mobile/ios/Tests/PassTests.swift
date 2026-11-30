import StoreKit
import StoreKitTest
import XCTest
@testable import Kaivo

/// Buying the pass against the local StoreKit test store (Kaivo.storekit), with byPhil stood in for.
@MainActor
final class PassTests: XCTestCase {
    private var vault = SyncVault(scope: "test-pass")
    private var store: SKTestSession!

    override func setUp() async throws {
        FakeByPhil.reset()
        vault = SyncVault(scope: "test-pass-" + UUID().uuidString)
        store = try SKTestSession(configurationFileNamed: "Kaivo")
        store.disableDialogs = true
        store.clearTransactions()
    }
    override func tearDown() { store?.clearTransactions(); try? vault.write("session", nil) }

    private func signedIn() async -> (Account, PassStore) {
        let record = #"{"id":"abcdefghij12345","email":"a@example.org","subscription_status":"free"}"#
        FakeByPhil.answer("/v1/auth/request-otp", 200, #"{"success":true,"otpId":"o1"}"#)
        FakeByPhil.answer("/v1/auth/verify-otp", 200, #"{"success":true,"token":"\#(FakeByPhil.token(ends: .now + 30 * 86_400))","record":\#(record)}"#)
        let account = Account(api: ByPhilAPI(base: URL(string: "https://byphil.test")!, session: FakeByPhil.session), vault: vault)
        account.email = "a@example.org"
        await account.sendCode()
        account.code = "1234"
        await account.confirm()
        return (account, PassStore(account: account))
    }

    /// The test store is not always there at once; says what it answered when it stays empty.
    private func loaded(_ pass: PassStore) async -> Bool {
        for _ in 0..<20 {
            await pass.load()
            if !pass.products.isEmpty { return true }
            try? await Task.sleep(for: .milliseconds(500))
        }
        do { print("PassTests: products", try await Product.products(for: PassStore.productIDs).map(\.id)) } catch { print("PassTests: the store said", error) }
        return false
    }

    private func unfinished() async -> Int {
        var n = 0
        for await _ in Transaction.unfinished { n += 1 }
        return n
    }

    func testBothPlansAreOffered() async {
        let (_, pass) = await signedIn()
        _ = await loaded(pass)
        XCTAssertEqual(pass.products.map(\.id), PassStore.productIDs)
    }

    func testAPurchaseIsHandedOverWithTheAccountAndFinished() async throws {
        let (account, pass) = await signedIn()
        FakeByPhil.answer("/v1/billing/apple/claim", 200, #"{"success":true,"active":true,"record":{"id":"abcdefghij12345","email":"a@example.org","subscription_status":"active"}}"#)
        _ = await loaded(pass)
        await pass.buy(try XCTUnwrap(pass.products.first))
        XCTAssertTrue(account.hasPass, "notice: \(String(describing: pass.notice))")
        let claim = try XCTUnwrap(FakeByPhil.asked.last { $0.path == "/v1/billing/apple/claim" })
        let sent = try XCTUnwrap(JSONSerialization.jsonObject(with: claim.body) as? [String: String])["transaction"]
        let part = try XCTUnwrap(sent?.split(separator: ".").dropFirst().first)
        var base = part.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while base.count % 4 != 0 { base += "=" }
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(Data(base64Encoded: base))) as? [String: Any])
        XCTAssertEqual((payload["appAccountToken"] as? String)?.lowercased(), "a15bca5e-000d-869e-a8c6-3fb6ba12a945")
        let open = await unfinished()
        XCTAssertEqual(open, 0)
    }

    func testWhatCouldNotBeHandedOverComesBack() async throws {
        let (account, pass) = await signedIn()
        FakeByPhil.answer("/v1/billing/apple/claim", 503, "{}")
        _ = await loaded(pass)
        await pass.buy(try XCTUnwrap(pass.products.first))
        XCTAssertFalse(account.hasPass)
        XCTAssertEqual(pass.notice, .later)
        let open = await unfinished()
        XCTAssertEqual(open, 1)
        FakeByPhil.answer("/v1/billing/apple/claim", 200, #"{"success":true,"active":true,"record":{"id":"abcdefghij12345","email":"a@example.org","subscription_status":"active"}}"#)
        await pass.finishOpen()
        XCTAssertTrue(account.hasPass)
    }
}
