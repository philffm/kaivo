import SwiftUI
import UIKit

/// "Sync": the library the browser keeps in an encrypted place, joined with the code it shows for a phone.
struct LibrarySyncView: View {
    @Environment(SyncModel.self) private var sync
    @Environment(Account.self) private var account
    /// What byPhil says about the cloud of the signed-in account; nil before it answered.
    @State private var cloud: ByPhilAPI.Cloud?
    @State private var asking = false
    /// Before writing back is switched on, the backup is asked for.
    @State private var backup = false
    @State private var picking = false
    @State private var scanning = false
    @State private var scanned: String?

    var body: some View {
        Group {
            if sync.joining || (sync.fetching && sync.state?.last?.at == nil) {
                running
            } else if let offer = sync.offer {
                found(offer)
            } else if let state = sync.state {
                connected(state)
            } else {
                start
            }
        }
        .navigationTitle("Sync")
        .navigationBarTitleDisplayMode(.inline)
        .task { await sync.refresh() }
        .task(id: account.session?.token) {
            guard let token = account.session?.token else { cloud = nil; return }
            cloud = try? await account.api.cloud(token: token)
        }
        .sheet(isPresented: $backup) { BackupFirst { Task { await sync.setWriteBack(true) } } }
        .sheet(isPresented: $scanning, onDismiss: {
            guard let code = scanned else { return }
            scanned = nil
            Task { await sync.read(code) }
        }) {
            CodeScanner { scanned = $0 }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
            if case .success(let folder) = result { Task { await sync.read(folder: folder) } }
        }
    }

    // MARK: - Not connected

    private var start: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 32, weight: .semibold))
                        .foregroundStyle(Color(.systemBackground))
                        .frame(width: 68, height: 68)
                        .background(KaivoTokens.accent, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                        .accessibilityHidden(true)
                    Text("Your library from the computer").font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
                    Text("Articles and highlights from your encrypted place on Nextcloud, WebDAV or S3.").foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            Section {
                if account.hasPass && cloud?.available == true {
                    NavigationLink { CloudSetupView() } label: { cloudRow(Text("No server to set up. Encrypted on this device.")) }
                        .accessibilityIdentifier("sync-cloud")
                } else if !account.hasPass {
                    NavigationLink { PassView() } label: { cloudRow(Text("Part of the Support Pass.")) }
                        .accessibilityIdentifier("sync-cloud")
                } else {
                    cloudRow(Text("Not available yet.")).foregroundStyle(.secondary)
                }
            }
            Section {
                Label("On your computer, in Kaivou: Settings → Backup & sync → your place", systemImage: "1.circle")
                Label("Show code for the phone", systemImage: "2.circle")
                Label("Scan the QR code with the camera of this device", systemImage: "3.circle")
            } header: {
                Text("Your own place")
            } footer: {
                problem
            }
            Section {
                Button { picking = true } label: { Label("Choose a folder", systemImage: "folder") }
                    .disabled(!sync.available)
                    .accessibilityIdentifier("choose-folder")
            } footer: {
                Text("A place in a folder, for example in iCloud Drive? Choose that folder. This iPhone only reads it.")
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                primary("Scan code") { scanning = true }
                    .disabled(!sync.available)
                    .accessibilityIdentifier("sync-scan")
                Button("Paste code") { Task { await sync.read(UIPasteboard.general.string ?? "") } }
                    .frame(minHeight: 44)
                    .disabled(!sync.available)
                // with the pass a library can also be started here, in the cloud
                if !account.hasPass { Text("No place yet? You set it up on your computer.").font(.footnote).foregroundStyle(.secondary) }
            }
            .padding([.horizontal, .bottom], 16)
            .padding(.top, 8)
            .frame(maxWidth: .infinity)
            .background(.bar)
        }
    }

    // MARK: - A code has been read

    private func found(_ offer: SyncModel.Offer) -> some View {
        @Bindable var sync = sync
        // a code of byPhil Cloud holds no login: the account signed in here is the login
        let cloudCode = offer.info.service == "cloud"
        return List {
            if cloudCode {
                // what the code brought, and what is still missing
                Section {
                    LabeledContent("Type") { Text(verbatim: "byPhil Cloud") }
                    step("Code read", Text("Done"))
                    if offer.info.words { step("Passphrase", Text("In the code")) }
                    step("Sign in", account.signedIn ? Text("Done") : Text("Missing"), done: account.signedIn)
                } header: {
                    Text("From the code")
                } footer: {
                    if offer.info.words { problem }
                }
                if !account.signedIn {
                    Section { Text("Sign in with the account you use on your computer.") }
                    SignInSections()
                }
            } else if offer.info.service == "folder" {
                Section("From Files") {
                    LabeledContent("Folder") { Text(verbatim: offer.info.folder == "." ? offer.info.server : offer.info.server + "/" + offer.info.folder) }
                }
            } else {
                Section("From the code") {
                    LabeledContent("Server") { Text(verbatim: offer.info.server) }
                    LabeledContent("Type") { Text(verbatim: offer.info.service == "s3" ? "S3" : "Nextcloud / WebDAV") }
                    LabeledContent("Folder") { Text(verbatim: offer.info.folder) }
                }
            }
            if offer.info.words {
                if !cloudCode { Section { Label("The passphrase is part of the code.", systemImage: "key") } footer: { problem } }
            } else {
                Section {
                    SecureField("Six words", text: $sync.passphrase)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityLabel("Passphrase")
                        .accessibilityIdentifier("passphrase")
                        .onSubmit { Task { await sync.connect(account: account.user?.id) } }
                } header: {
                    Text("Passphrase")
                } footer: {
                    VStack(alignment: .leading, spacing: 8) {
                        problem
                        Text("The words Kaivou showed you when the place was made. Spaces or dashes both work.")
                        if offer.info.service == "folder" { Text("On your computer in Kaivou, open your place and choose “Show passphrase”.") }
                    }
                }
            }
            if sync.state != nil {
                Section { Text("Connecting replaces the library you are connected to now.").font(.footnote) }
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                Text(offer.info.service == "folder" ? "This iPhone only reads this folder." : "Connecting only fetches. Writing back stays off until you switch it on.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                primary("Connect") { Task { await sync.connect(account: account.user?.id) } }
                    .disabled((!offer.info.words && sync.passphrase.trimmingCharacters(in: .whitespaces).isEmpty) || (cloudCode && !account.signedIn))
                Button("Cancel") { sync.back() }.frame(minHeight: 44)
            }
            .padding([.horizontal, .bottom], 16)
            .padding(.top, 8)
            .frame(maxWidth: .infinity)
            .background(.bar)
        }
    }

    /// One thing a connection needs, with a mark and words for whether it is there.
    private func step(_ name: LocalizedStringKey, _ value: Text, done: Bool = true) -> some View {
        LabeledContent(name) {
            HStack(spacing: 6) {
                Image(systemName: done ? "checkmark.circle.fill" : "exclamationmark.circle").accessibilityHidden(true)
                value
            }
            .foregroundStyle(done ? KaivoTokens.accent : Color.primary)
        }
    }

    // MARK: - Fetching for the first time

    private var running: some View {
        VStack(spacing: 14) {
            SyncRing()
            Text("Fetching your library").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Text("You can keep using the app.").font(.subheadline).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
    }

    // MARK: - Connected

    private func connected(_ state: LibrarySync.State) -> some View {
        List {
            Section {
                VStack(spacing: 12) {
                    SyncRing()
                    Group {
                        if sync.running && sync.sending {
                            Text("Sending to your place")
                        } else if sync.running {
                            Text("Fetching your library")
                        } else if sync.failed {
                            Text("Last sync failed")
                        } else {
                            Text("All up to date")
                        }
                    }
                    .font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                    Group {
                        if sync.running {
                            Text("You can keep using the app.")
                        } else if let date = state.last?.at.flatMap(FeedParser.parseDate) {
                            HStack(spacing: 4) {
                                if state.writesBack { Text("Last synced") } else { Text("Last fetched") }
                                Text(date, format: .relative(presentation: .named))
                            }
                        } else if state.writesBack {
                            Text("Not synced yet")
                        } else {
                            Text("Not fetched yet")
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            Section {
                Button { scanning = true } label: { Label("Scan another code", systemImage: "qrcode.viewfinder") }
                    .disabled(sync.fetching)
            }
            Section {
                LabeledContent("Articles") { Text(verbatim: state.articles.formatted()) }
                if state.service == "cloud" {
                    LabeledContent("Server") { Text(verbatim: "byPhil Cloud") }
                } else if state.service == "folder" {
                    LabeledContent("Folder") { Text(verbatim: state.root == "." ? state.server ?? "" : (state.server ?? "") + "/" + state.root) }
                } else {
                    LabeledContent("Server") { Text(verbatim: state.server ?? "") }
                    LabeledContent("Folder") { Text(verbatim: state.root) }
                }
            }
            Section {
                Button {
                    Task { await sync.fetch() }
                } label: {
                    Text("Sync now").fontWeight(.semibold).frame(maxWidth: .infinity)
                }
                .disabled(sync.fetching)
            } footer: {
                problem
            }
            if state.service == "folder" {
                Section { Text("This iPhone only reads this folder.").font(.footnote) }
            } else {
            Section {
                Toggle("Write back", isOn: Binding(get: { state.writesBack }, set: { on in
                    if on { backup = true } else { Task { await sync.setWriteBack(false) } }
                }))
                .accessibilityIdentifier("write-back")
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Off: the app only fetches. On: reading progress, highlights, comments, notes, questions and summaries go to your place too, and the articles saved on this iPhone join your library, also those from before.")
                    Text("Feeds you add or remove on this iPhone are added or removed in your library too.")
                    Text("Deleting articles on this iPhone does not delete them in your library yet.")
                }
            }
            }
            if !sync.shelf.books.isEmpty {
                Section {
                    LabeledContent("Books on this iPhone") {
                        Text(verbatim: "\(sync.shelf.here.count) / \(sync.shelf.books.count) · \(sync.shelf.bytesHere.formatted(.byteCount(style: .file)))")
                    }
                    Button("Remove all from this iPhone") { sync.shelf.removeAll() }
                        .disabled(sync.shelf.here.isEmpty)
                } footer: {
                    Text("They stay in your library and are downloaded again when you open them.")
                }
            }
            Section {
                Button("Disconnect…", role: .destructive) { asking = true }
                    .disabled(sync.fetching)
                    .confirmationDialog("The login is deleted from this device. Fetched articles stay.", isPresented: $asking, titleVisibility: .visible) {
                        Button("Disconnect", role: .destructive) { Task { await sync.leave() } }
                        Button("Cancel", role: .cancel) {}
                    }
            }
        }
    }

    // MARK: -

    @ViewBuilder
    private var problem: some View {
        if let problem = sync.problem {
            Group {
                switch problem {
                case .notACode: Text("This is not a Kaivou library code.")
                case .wrongWords: Text("The passphrase does not fit this place. Nothing was changed.")
                case .noLibrary: Text("There is no Kaivou library in that folder yet. Set up sync on your computer first.")
                case .onItsWay: Text("iCloud is still downloading files. Sync again in a moment.")
                case .login: Text("The server did not accept the login.")
                case .signIn: Text("Sign in under Settings → Account to use byPhil Cloud.")
                case .passNeeded: Text("byPhil Cloud needs the Support Pass.")
                case .full: Text("Your cloud storage is full.")
                case .needsHTTPS: Text("This address needs https.")
                case .other(let said): Text(verbatim: said)
                }
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.red)
        }
    }

    private func cloudRow(_ line: Text) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: "byPhil Cloud").font(.headline)
                line.font(.subheadline).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: "lock.icloud")
        }
    }

    private func primary(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.body.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
    }
}

/// Asked before the phone may change the place for the first time: a backup made on the computer.
private struct BackupFirst: View {
    let on: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(SyncModel.self) private var sync
    /// What the switch adds to the library, said before it is switched on.
    @State private var waiting: LibrarySync.Waiting?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("From now on this iPhone changes your place. Save your library on your computer first.")
                    Text("Feeds you add or remove on this iPhone are added or removed in your library too.")
                }
                if let waiting, waiting.articles + waiting.summaries + waiting.questions > 0 {
                    Section("Added to your library") {
                        LabeledContent("Articles saved on this iPhone") { Text(verbatim: waiting.articles.formatted()) }
                        LabeledContent("Summaries written on this iPhone") { Text(verbatim: waiting.summaries.formatted()) }
                        if waiting.questions > 0 {
                            LabeledContent("Articles that get suggested questions") { Text(verbatim: waiting.questions.formatted()) }
                        }
                    }
                }
                Section {
                    Label("Open Kaivou on your computer: Settings", systemImage: "1.circle")
                    Label("Backup & sync", systemImage: "2.circle")
                    Label("Once, as a file → Save to a file, with your articles", systemImage: "3.circle")
                }
                // in the list, so that it never covers the steps, whatever the text size
                Section {
                    Button {
                        on()
                        dismiss()
                    } label: {
                        Text("The backup is made, switch on").frame(maxWidth: .infinity, minHeight: 34)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(KaivoTokens.accent)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }
            .task { waiting = await sync.waiting() }
            .navigationTitle("A backup first")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}
