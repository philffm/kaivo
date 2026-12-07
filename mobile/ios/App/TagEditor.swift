import SwiftUI

/// Tags as chips that can be taken away, and a field below that completes from the tags already in use, so that
/// "AI" and "ai" do not become two. The same for articles, books and feeds.
struct TagEditor: View {
    @Binding var tags: [String]
    /// The tags in use elsewhere, most used first.
    let known: [TopicBubbles.Topic]
    var prompt: LocalizedStringKey = "Add a topic"
    @State private var typed = ""
    /// The suggestion Return takes; the arrow keys move it.
    @State private var picked = 0
    @FocusState private var focused: Bool

    /// What Return can take, in the order shown: tags in use first, a new one last.
    private var options: [String] {
        matches.map(\.name) + (isNew ? [typed.trimmingCharacters(in: .whitespaces)] : [])
    }

    private var matches: [TopicBubbles.Topic] {
        let words = typed.trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty else { return [] }
        return known.filter { topic in
            topic.name.localizedCaseInsensitiveContains(words) && !tags.contains { $0.caseInsensitiveCompare(topic.name) == .orderedSame }
        }
        .prefix(5).map { $0 }
    }

    private var isNew: Bool {
        let words = typed.trimmingCharacters(in: .whitespaces)
        return !words.isEmpty && !known.contains { $0.name.caseInsensitiveCompare(words) == .orderedSame }
            && !tags.contains { $0.caseInsensitiveCompare(words) == .orderedSame }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !tags.isEmpty {
                ChipFlow(spacing: 8) {
                    ForEach(tags, id: \.self) { tag in
                        Button { withAnimation(.snappy) { tags.removeAll { $0 == tag } } } label: {
                            HStack(spacing: 6) {
                                Text(verbatim: tag).lineLimit(1)
                                Image(systemName: "xmark").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                            }
                            .font(.footnote.weight(.medium))
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(KaivoTokens.accent.opacity(0.14), in: Capsule())
                            .frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove topic \(tag)")
                    }
                }
            }
            TextField(prompt, text: $typed)
                .focused($focused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit {
                    let all = options
                    add(all.indices.contains(picked) ? all[picked] : typed)
                    focused = true
                }
                // a keyboard (iPad, Mac): arrows choose, ⌫ in an empty field takes the last tag, esc empties the field
                .onKeyPress(.downArrow) { step(1) }
                .onKeyPress(.upArrow) { step(-1) }
                .onKeyPress(.delete) {
                    guard typed.isEmpty, !tags.isEmpty else { return .ignored }
                    withAnimation(.snappy) { _ = tags.removeLast() }
                    return .handled
                }
                .onKeyPress(.escape) {
                    guard !typed.isEmpty else { return .ignored }
                    typed = ""
                    return .handled
                }
                // a comma ends a tag, as it did when topics were typed as a line
                .onChange(of: typed) { _, now in
                    picked = 0
                    guard now.contains(where: { ",;、，".contains($0) }) else { return }
                    for part in now.split(whereSeparator: { ",;、，".contains($0) }) { add(String(part)) }
                    typed = ""
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(focused ? KaivoTokens.accent : Color(.separator), lineWidth: focused ? 1.5 : 0.5))
                .accessibilityIdentifier("topic-field")
            if !matches.isEmpty || isNew {
                VStack(spacing: 0) {
                    ForEach(Array(matches.enumerated()), id: \.element.id) { index, topic in
                        suggestion(index) { add(topic.name) } label: {
                            Text(verbatim: topic.name)
                            Spacer()
                            Text(verbatim: "\(topic.count)").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    if isNew {
                        let words = typed.trimmingCharacters(in: .whitespaces)
                        suggestion(matches.count) { add(words) } label: {
                            Label { Text("Create “\(words)”") } icon: { Image(systemName: "plus") }
                            Spacer()
                        }
                    }
                }
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    private func suggestion(_ index: Int, _ action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button(action: { action(); focused = true }) {
            HStack { label() }.padding(.horizontal, 14).frame(minHeight: 44)
                // the one Return takes
                .background(index == picked ? KaivoTokens.accent.opacity(0.12) : .clear)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(index == picked ? .isSelected : [])
    }

    private func step(_ by: Int) -> KeyPress.Result {
        let count = options.count
        guard count > 0 else { return .ignored }
        picked = (picked + by + count) % count
        return .handled
    }

    /// Takes the spelling already in use, and each tag once.
    private func add(_ raw: String) {
        let words = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        defer { typed = "" }
        guard !words.isEmpty, !tags.contains(where: { $0.caseInsensitiveCompare(words) == .orderedSame }) else { return }
        let name = known.first { $0.name.caseInsensitiveCompare(words) == .orderedSame }?.name ?? words
        withAnimation(.snappy) { tags.append(name) }
    }
}

/// Several things at once (feeds): every tag in use with a tick, a search that also creates one. A tick shown half
/// (a dash) means some of them have it; leaving it so changes nothing.
struct TagChecklist: View {
    let title: LocalizedStringKey
    /// The tags in use, and how many of the chosen things have each.
    let known: [TopicBubbles.Topic]
    let have: [String: Int]
    let total: Int
    let apply: (_ add: [String], _ remove: [String]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    /// nil: as it is; true: all get it; false: none keep it.
    @State private var choice: [String: Bool] = [:]
    @State private var created: [String] = []

    private var names: [String] {
        let all = created + known.map(\.name).filter { name in !created.contains { $0.caseInsensitiveCompare(name) == .orderedSame } }
        let words = search.trimmingCharacters(in: .whitespaces)
        return words.isEmpty ? all : all.filter { $0.localizedCaseInsensitiveContains(words) }
    }

    var body: some View {
        NavigationStack {
            List {
                let words = search.trimmingCharacters(in: .whitespaces)
                if !words.isEmpty, !(created + known.map(\.name)).contains(where: { $0.caseInsensitiveCompare(words) == .orderedSame }) {
                    Button { created.insert(words, at: 0); choice[words] = true; search = "" } label: {
                        Label { Text("Create “\(words)”") } icon: { Image(systemName: "plus") }
                    }
                }
                ForEach(names, id: \.self) { name in
                    let now = state(name)
                    Button {
                        choice[name] = now != true
                        Haptic.chosen()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: now == true ? "checkmark.circle.fill" : now == nil ? "minus.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(now == false ? Color(.tertiaryLabel) : KaivoTokens.accent)
                            Text(verbatim: name).foregroundStyle(.primary)
                            Spacer()
                            if let count = known.first(where: { $0.name == name })?.count { Text("\(count)").font(.footnote).foregroundStyle(.secondary) }
                        }
                        .frame(minHeight: 36)
                    }
                    .accessibilityValue(now == true ? Text("All") : now == nil ? Text("Some") : Text("None"))
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find or create a topic")
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        apply(choice.filter(\.value).map(\.key), choice.filter { !$0.value }.map(\.key))
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }

    /// true: all have it, false: none, nil: some.
    private func state(_ name: String) -> Bool? {
        if let chosen = choice[name] { return chosen }
        let count = have.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value ?? 0
        return count == 0 ? false : count >= total ? true : nil
    }
}
