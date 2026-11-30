import AuthenticationServices
import CryptoKit
import Foundation
import UIKit

/// "Sign in with Apple": the value that ties Apple's answer to this request, and a fresh confirmation before an account
/// that uses it is deleted.
enum AppleSignIn {
    static func newNonce() -> String { (0..<32).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max)) }.joined() }

    /// What goes into the request to Apple; byPhil gets the value itself and compares.
    static func hashed(_ nonce: String) -> String { SHA256.hash(data: Data(nonce.utf8)).map { String(format: "%02x", $0) }.joined() }

    /// Asks Apple again and answers with the code byPhil needs to revoke; nil when the reader stops.
    @MainActor
    static func confirm() async -> String? {
        let asking = Asking()
        return await asking.run()
    }

    @MainActor
    private final class Asking: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
        private var answer: CheckedContinuation<String?, Never>?
        private var controller: ASAuthorizationController?

        func run() async -> String? {
            await withCheckedContinuation { continuation in
                answer = continuation
                let controller = ASAuthorizationController(authorizationRequests: [ASAuthorizationAppleIDProvider().createRequest()])
                controller.delegate = self
                controller.presentationContextProvider = self
                self.controller = controller
                controller.performRequests()
            }
        }

        private func finish(_ code: String?) {
            answer?.resume(returning: code)
            answer = nil
            controller = nil
        }

        func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
            let credential = authorization.credential as? ASAuthorizationAppleIDCredential
            finish(credential?.authorizationCode.map { String(decoding: $0, as: UTF8.self) })
        }

        func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) { finish(nil) }

        func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            return scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first.map { UIWindow(windowScene: $0) } ?? ASPresentationAnchor()
        }
    }
}
