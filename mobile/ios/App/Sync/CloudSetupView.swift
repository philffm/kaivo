import SwiftUI
import UIKit

/// Connect to Kaivou Cloud: join the library that is there with its six words, or start one from this device.
struct CloudSetupView: View {
    @Environment(SyncModel.self) private var sync
    @Environment(Account.self) private var account
    @Environment(\.dismiss) private var dismiss
    /// Whether the cloud holds a library; nil while it is asked.
    @State private var exists: Bool?
    @State private var asked = false
    @State private var words = ""
    @State private var remember = true
    @State private var deleting = false
    @State private var scanning = false
    @State private var scanned: String?

    var body: some View {
        Form {
            if sync.joining {
                Section { HStack { ProgressView(); Text("Connecting") } }
            } else if sync.deleting {
                Section { HStack { ProgressView(); Text("Deleting") } } footer: { Text("This can take a few minutes. Keep Kaivou open.") }
            } else if exists == true {
                join
            } else if exists == false {
                start
            } else if asked {
                Section { Button("Try again") { Task { await look() } } } footer: { problem }
            } else {
                Section { ProgressView() }
            }
            if !sync.joining && !sync.deleting { fromComputer }
        }
        .sheet(isPresented: $scanning, onDismiss: {
            guard let code = scanned else { return }
            scanned = nil
            take(code)
        }) {
            CodeScanner { scanned = $0 }
        }
        .navigationTitle(Text(verbatim: "Kaivou Cloud"))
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

    /// The connection made on the computer, taken over with the code it shows.
    private var fromComputer: some View {
        Section {
            Button { scanning = true } label: { Label("Scan code", systemImage: "qrcode.viewfinder") }
                .accessibilityIdentifier("cloud-scan")
            Button { take(UIPasteboard.general.string ?? "") } label: { Label("Paste code", systemImage: "doc.on.clipboard") }
        } header: {
            Text("Already set up on your computer?")
        } footer: {
            Text("On your computer, in Kaivou: Settings → Backup & sync → your place → Show code for the phone.")
        }
    }

    /// A code that is one leads to the screen that asks before it connects.
    private func take(_ code: String) {
        Task {
            await sync.read(code)
            if sync.offer != nil { dismiss() }
        }
    }

    private func connect(new: Bool) {
        guard let id = account.user?.id else { return }
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            guard await sync.connectCloud(words: words, account: id, new: new) else {
                // words kept from an earlier library do not fit this one
                if sync.problem == .wrongWords && words == CloudWords.read(account: id) { CloudWords.forget(account: id) }
                return
            }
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
                Text("The words Kaivou showed you when the library was made. Spaces or dashes both work.")
            }
        }
        // without the words nobody can open what is there: the one way on is to delete it and start over
        Section {
            Button("Forgot the words? Delete the cloud library…", role: .destructive) { deleting = true }
                .accessibilityIdentifier("cloud-delete")
                .confirmationDialog("Delete everything in Kaivou Cloud?", isPresented: $deleting, titleVisibility: .visible) {
                    Button("Delete everything", role: .destructive) { Task { await deleteCloud() } }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("This cannot be undone. Every library and backup in your Kaivou Cloud is deleted. Your other devices have to connect again with new words, and changes they have not sent are lost. Articles on your devices stay.")
                }
        }
    }

    private func deleteCloud() async {
        guard let id = account.user?.id, await sync.deleteCloud() else { return }
        CloudWords.forget(account: id)
        words = ""
        await look()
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
                case .signIn: Text("Sign in under Settings → Account to use Kaivou Cloud.")
                case .passNeeded: Text("Kaivou Cloud needs the Support Pass.")
                case .full: Text("Your cloud storage is full.")
                case .notACode: Text("This is not a Kaivou library code.")
                case .other(let said): Text(verbatim: said)
                default: Text("Kaivou Cloud did not answer. Check your connection.")
                }
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(KaivoTokens.dangerText)
        }
    }
}
