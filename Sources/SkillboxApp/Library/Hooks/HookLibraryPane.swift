import SwiftUI
import SkillboxCore

/// Hooks in the library: the same list, search, edit and removal as plugins. Where a hook goes is
/// the assignment button; writing it is the synchronization of that place.
struct HookLibraryPane: View {
    let model: AppModel
    let search: String
    @State private var editing: HookDefinition?
    @State private var adding = false
    @State private var deleting: HookDefinition?
    @State private var usageForDeletion: UsageReport?
    @State private var selected = Set<UUID>()
    @State private var confirmBatchDelete = false
    private var checked: Set<UUID> { selected.intersection(model.hookLibrary.map(\.id)) }
    var visible: [HookDefinition] {
        model.hookLibrary.filter { search.isEmpty || $0.name.localizedStandardContains(search) || $0.event.localizedStandardContains(search) || $0.command.localizedStandardContains(search) }
    }

    var body: some View {
        VStack(spacing: 0) {
            ActionBar {
                if checked.count < 2 {
                    Button { adding = true } label: { Label("Dodaj hook", systemImage: "plus") }.buttonStyle(.borderedProminent)
                } else {
                    Text("Wybrano \(checked.count)").rowMetadata()
                    Button(role: .destructive) { confirmBatchDelete = true } label: { Label("Usuń", systemImage: "trash") }.buttonStyle(.bordered).disabled(model.isWorking)
                    Button("Odznacz") { selected.removeAll() }.buttonStyle(.bordered)
                }
                Spacer()
                Button { Task { await model.checkHooks() } } label: { Label("Sprawdź komendy", systemImage: "stethoscope") }
                    .disabled(model.isWorking || model.hookLibrary.isEmpty)
                    .help("Sprawdza, czy program każdego hooka istnieje. Niczego nie uruchamia.")
                Text("\(visible.count) w bibliotece").rowMetadata()
            }
            List(visible, selection: $selected) { item in
                HStack(alignment: .top, spacing: Space.row) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: Space.row) {
                            Text(item.name).rowTitle()
                            MetaBadge(text: item.matcher.isEmpty ? item.event : "\(item.event) · \(item.matcher)")
                        }
                        Text(item.command).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary).lineLimit(2)
                        Text(item.tools.map { $0 == .claude ? "Claude Code" : "Codex" }.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let check = model.hookCheck[item.name] {
                        Image(systemName: check.hasErrors ? "xmark.circle.fill" : check.problems.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(check.hasErrors ? .red : check.problems.isEmpty ? .green : .orange)
                            .help(check.problems.isEmpty ? "Bez problemów" : check.problems.map(\.message).joined(separator: "\n"))
                            .accessibilityLabel(check.problems.isEmpty ? "Bez problemów" : check.problems.map(\.message).joined(separator: ", "))
                    }
                    AssignmentButton(model: model, item: .hook(item.id), name: item.name)
                    RowMenu {
                        Button("Edytuj…") { editing = item }
                        Divider()
                        Button("Usuń z biblioteki…", role: .destructive) { deleting = item }
                    }
                }.padding(.vertical, 5)
            }
            .contextMenu(forSelectionType: UUID.self) { ids in
                if ids.count == 1, let item = model.hookLibrary.first(where: { ids.contains($0.id) }) {
                    Button("Edytuj…") { editing = item }
                    Divider()
                    Button("Usuń z biblioteki…", role: .destructive) { deleting = item }
                } else if ids.count > 1 {
                    Button("Usuń zaznaczone (\(ids.count))…", role: .destructive) { selected = ids; confirmBatchDelete = true }
                }
            } primaryAction: { ids in editing = ids.count == 1 ? model.hookLibrary.first { ids.contains($0.id) } : nil }
        }
        .onDeleteCommand { if checked.count == 1 { deleting = model.hookLibrary.first { checked.contains($0.id) } } else if !checked.isEmpty { confirmBatchDelete = true } }
        .sheet(isPresented: $adding) { HookEditor(model: model, hook: nil) }
        .sheet(item: $editing) { item in HookEditor(model: model, hook: item) }
        .confirmationDialog("Usunąć hook \(deleting?.name ?? "") z biblioteki?", presenting: $deleting) { deleting in
            Button("Usuń z biblioteki", role: .destructive) { Task { await model.deleteHooks([deleting.id]) } }
            Button("Anuluj", role: .cancel) {}
        } message: { _ in Text("\((usageForDeletion?.summary).map { "Wybrany przez: \($0). " } ?? "")Hook zniknie z biblioteki i z wyboru. Z plików Claude Code i Codex usunie go następna synchronizacja tych miejsc.") }
        .confirmationDialog("Usunąć \(PolishNoun.hook(checked.count)) z biblioteki?", isPresented: $confirmBatchDelete) {
            Button("Usuń \(PolishNoun.hook(checked.count))", role: .destructive) { let ids = checked; selected.removeAll(); Task { await model.deleteHooks(ids) } }
            Button("Anuluj", role: .cancel) {}
        } message: { Text("Hooki znikną z biblioteki i z wyboru. Z plików Claude Code i Codex usunie je następna synchronizacja tych miejsc.") }
        .task(id: deleting?.id) { usageForDeletion = deleting == nil ? nil : await model.usage(ofHook: deleting!.id) }
    }
}

/// Adding and correcting share one form. Editing keeps the hook's identity, so every place that
/// chose it gets the correction at its next synchronization.
struct HookEditor: View {
    @Environment(\.dismiss) private var dismiss
    let model: AppModel
    let hook: HookDefinition?
    @State private var name = ""
    @State private var event = "PreToolUse"
    @State private var matcher = ""
    @State private var command = ""
    @State private var timeout = ""
    @State private var claude = true
    @State private var codex = true
    @State private var error = ""

    private var events: [String] { HookDefinition.knownEvents.contains(event) ? HookDefinition.knownEvents : [event] + HookDefinition.knownEvents }
    private var tools: [Tool] { (claude ? [Tool.claude] : []) + (codex ? [.codex] : []) }
    private var timeoutValid: Bool { timeout.trimmingCharacters(in: .whitespaces).isEmpty || Int(timeout.trimmingCharacters(in: .whitespaces)).map { $0 > 0 } == true }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(hook == nil ? "Dodaj hook" : "Edytuj hook").font(.title2.bold())
            if let hook {
                AssignmentButton(model: model, item: .hook(hook.id), name: hook.name, detailed: true)
            } else {
                Text("Hook trafia do biblioteki. Przypiszesz go potem do projektów albo do Tego Maca.").rowMetadata()
            }
            Form {
                TextField("Nazwa", text: $name, prompt: Text("np. formatuj-po-edycji"))
                Picker("Zdarzenie", selection: $event) {
                    ForEach(events, id: \.self) { item in Text(item + Self.clientsSuffix(item)).tag(item) }
                }
                TextField("Matcher", text: $matcher, prompt: Text("opcjonalnie, np. Bash albo Edit|Write"))
                LabeledContent("Komenda") {
                    TextEditor(text: $command).font(.system(.body, design: .monospaced)).frame(height: 75).overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                }
                TextField("Limit czasu (s)", text: $timeout, prompt: Text("domyślny klienta"))
                LabeledContent("Klienci") {
                    HStack {
                        Toggle("Claude Code", isOn: $claude).toggleStyle(.checkbox)
                        Toggle("Codex", isOn: $codex).toggleStyle(.checkbox)
                    }
                }
            }
            Text("Komenda uruchomi się na tym Macu przy każdym takim zdarzeniu. Codex pyta o zgodę na nowy lub zmieniony hook w /hooks.").font(.caption).foregroundStyle(.secondary)
            if !error.isEmpty { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            HStack {
                Spacer()
                Button("Anuluj") { dismiss() }
                Button(hook == nil ? "Dodaj" : "Zapisz") { Task { await save() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || tools.isEmpty || !timeoutValid || model.isWorking)
            }
        }
        .padding(24).sheetFrame(width: 600, height: 560)
        .onAppear { load() }
    }

    private static func clientsSuffix(_ event: String) -> String {
        switch (HookDefinition.supports(.claude, event: event), HookDefinition.supports(.codex, event: event)) {
        case (true, false): " — tylko Claude Code"
        case (false, true): " — tylko Codex"
        default: ""
        }
    }

    private func load() {
        guard let hook else { return }
        name = hook.name; event = hook.event; matcher = hook.matcher; command = hook.command
        timeout = hook.timeout.map(String.init) ?? ""
        claude = hook.tools.contains(.claude); codex = hook.tools.contains(.codex)
    }

    /// The sheet stays open when the library refuses the values, with the reason next to the fields.
    private func save() async {
        error = ""
        let seconds = Int(timeout.trimmingCharacters(in: .whitespaces))
        let edited = HookDefinition(id: hook?.id ?? UUID(), name: name, event: event, matcher: matcher, command: command, timeout: seconds, tools: tools)
        if await model.saveHook(edited) { dismiss() } else { error = model.message }
    }
}
