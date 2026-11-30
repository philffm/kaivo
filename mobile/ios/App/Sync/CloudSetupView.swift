import SwiftUI
import UIKit

/// Connect to Kaivo Cloud: join the library that is there with its six words, or start one from this device.
struct CloudSetupView: View {
    @Environment(SyncModel.self) private var sync
    @Environment(Account.self) private var account
    @Environment(\.dismiss) private var dismiss
    /// Whether the cloud holds a library; nil while it is asked.
    @State private var exists: Bool?
    @State private var asked = false
    @State private var words = ""
    @State private var remember = true

    var body: some View {
        Form {
            if sync.joining {
                Section { HStack { ProgressView(); Text("Connecting") } }
            } else if exists == true {
                join
            } else if exists == false {
                start
            } else if asked {
                Section { Button("Try again") { Task { await look() } } } footer: { problem }
            } else {
                Section { ProgressView() }
            }
        }
        .navigationTitle(Text(verbatim: "Kaivo Cloud"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await look() }
    }

    private func look() async {
        asked = false
        exists = await sync.cloudHasLibrary()
        asked = true
        guard let id = account.user?.id else { return }
        if exists == true { words = CloudWords.read(account: id) ?? "" }
        if exists == false && words.isEmpty { words = await sync.suggestWords() }
    }

    private func connect(new: Bool) {
        guard let id = account.user?.id else { return }
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            guard await sync.connectCloud(words: words, account: id, new: new) else { return }
            if remember { CloudWords.save(words, account: id) } else { CloudWords.forget(account: id) }
            dismiss()
        }
    }

    @ViewBuilder
    private var join: some View {
        Section {
            SecureField("Six words", text: $words)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityLabel("Passphrase")
                .accessibilityIdentifier("cloud-words")
            Toggle("Remember in iCloud Keychain", isOn: $remember)
            Button("Connect") { connect(new: false) }
                .disabled(words.trimmingCharacters(in: .whitespaces).isEmpty)
        } header: {
            Text("Your library is in the cloud")
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                problem
                Text("The words Kaivo showed you when the library was made. Spaces or dashes both work.")
            }
        }
    }

    @ViewBuilder
    private var start: some View {
        Section {
            Text(verbatim: words)
                .font(.system(.title3, design: .monospaced))
                .textSelection(.enabled)
                .accessibilityIdentifier("cloud-new-words")
            Button("Copy") { UIPasteboard.general.string = words.split(separator: " ").joined(separator: "-") }
            Toggle("Remember in iCloud Keychain", isOn: $remember)
        } header: {
            Text("Your six words")
        } footer: {
            Text("Only these words open your library. Write them down or keep them in a password manager: nobody, not even byPhil, can recover them.")
        }
        Section {
            Button("I saved them, start") { connect(new: true) }
                .disabled(words.isEmpty)
                .accessibilityIdentifier("cloud-start")
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                problem
                Text("What you saved on this device goes to your cloud, encrypted, and changes stay in step.")
            }
        }
    }

    @ViewBuilder
    private var problem: some View {
        if let problem = sync.problem {
            Group {
                switch problem {
                case .wrongWords: Text("The passphrase does not fit this place. Nothing was changed.")
                case .signIn: Text("Sign in under Settings → Account to use Kaivo Cloud.")
                case .passNeeded: Text("Kaivo Cloud needs the Support Pass.")
                case .full: Text("Your cloud storage is full.")
                case .other(let said): Text(verbatim: said)
                default: Text("Kaivo Cloud did not answer. Check your connection.")
                }
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(KaivoTokens.dangerText)
        }
    }
}
