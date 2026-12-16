import SwiftUI
import SkillboxCore

struct AttachmentPicker: View {
    let skills: [Skill]
    let servers: [MCPServer]
    let docs: [AgentDoc]
    let claudePlugins: [ClaudePluginDefinition]
    let hooks: [HookDefinition]
    @Binding var selection: AttachmentSelection
    /// A project property rather than an attachment, so it stays a separate binding — and the global
    /// target has no repository to write a `.gitignore` into, which is why it can be left out.
    var manageGitignore: Binding<Bool>?
    /// The Mac itself takes skills and a document but no servers: the files a global MCP server
    /// would live in are ones Agentbox deliberately never writes. Showing that picker there would
    /// offer a choice nothing acts on.
    var forMac = false
    private var includesServers: Bool { !forMac }
    init(skills: [Skill], servers: [MCPServer], docs: [AgentDoc], claudePlugins: [ClaudePluginDefinition] = [], hooks: [HookDefinition] = [], selection: Binding<AttachmentSelection>, manageGitignore: Binding<Bool>? = nil, forMac: Bool = false) {
        self.skills = skills; self.servers = servers; self.docs = docs; self.claudePlugins = claudePlugins; self.hooks = hooks
        self._selection = selection; self.manageGitignore = manageGitignore; self.forMac = forMac
    }

    /// Tags only filter and select in one go now. They are never stored in the selection, so a new
    /// skill with that tag does not join a project by itself.
    private var availableTags: [String] { Array(Set(skills.flatMap(\.tags))).sorted() }
    private var mcpTags: [String] { Array(Set(servers.flatMap { $0.tags ?? [] })).sorted() }
    /// Folded sections, shared by every form that uses the picker and kept between launches.
    @AppStorage("AgentboxFoldedPickerSections") private var foldedStorage = "more"
    /// Narrows the skill and server lists, which run to dozens of entries. It only hides rows:
    /// a ticked item that does not match stays ticked, and the counts in the headers still say so.
    @State private var query = ""
    private var shownSkills: [Skill] { skills.filter { libraryMatches(name: $0.name, id: $0.id, tags: $0.tags, search: query, selectedTag: "") } }
    private var shownServers: [MCPServer] { servers.filter { libraryMatches(name: $0.name, id: $0.name, tags: $0.tags ?? [], search: query, selectedTag: "") } }
    private var chosenSkills: Int { selection.skillIDs.count }
    private var chosenServers: Int { selection.serverIDs.count }
    private var chosenPlugins: Int { claudePlugins.count { selection.claudePluginIDs?.contains($0.id) == true } }
    private var chosenHooks: Int { hooks.count { selection.hookIDs?.contains($0.id) == true } }
    private var noMatch: String { "Nic nie pasuje do „\(query)”." }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            TextField(includesServers ? "Szukaj skilli i serwerów MCP" : "Szukaj skilli", text: $query)
                .textFieldStyle(.roundedBorder)
            section("skills", title: "Skille", summary: "wybrane \(chosenSkills) z \(skills.count)") {
                HStack {
                    if !availableTags.isEmpty { selectAllMenu(title: "Zaznacz wszystkie z tagiem", tags: availableTags, skillIDs: skills) }
                    Spacer()
                }
                SkillCheckGrid(title: "Lista", skills: shownSkills, selection: $selection, emptyText: query.isEmpty ? "Biblioteka jest pusta." : noMatch)
            }
            if includesServers {
                section("mcp", title: "Serwery MCP", summary: "wybrane \(chosenServers) z \(servers.count)") {
                    HStack {
                        if !mcpTags.isEmpty { selectAllServerMenu(tags: mcpTags) }
                        Spacer()
                    }
                    GroupBox("Lista") {
                        if shownServers.isEmpty { Text(query.isEmpty ? "Brak serwerów w bibliotece." : noMatch).foregroundStyle(.secondary).padding(6).frame(maxWidth: .infinity, alignment: .leading) }
                        else { CheckGrid(minimum: 190) { ForEach(shownServers.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) { server in serverToggle(server) } }.padding(6) }
                    }
                }
            }
            if !claudePlugins.isEmpty {
                section("plugins", title: "Pluginy Claude", summary: "wybrane \(chosenPlugins) z \(claudePlugins.count)") { pluginSection }
            }
            if !hooks.isEmpty {
                section("hooks", title: "Hooki", summary: "wybrane \(chosenHooks) z \(hooks.count)") {
                    GroupBox("Lista") {
                        CheckGrid(minimum: 190) {
                            ForEach(hooks) { item in
                                Toggle(item.name, isOn: setBinding(item.id, in: hookIDsBinding)).toggleStyle(.checkbox)
                                    .help("\(item.event) · \(item.tools.map(\.rawValue).joined(separator: ", "))\n\(item.command)")
                            }
                        }.padding(6)
                    }
                }
            }
            section("more", title: forMac ? "Dokument" : "Więcej opcji", summary: moreSummary) {
                docSection
                if let manageGitignore {
                    GroupBox("Git") { Toggle("Dopisuj wygenerowane pliki MCP do .gitignore projektu", isOn: manageGitignore).toggleStyle(.checkbox).help("Agentbox dopisuje tylko własny blok i nigdy nie usuwa istniejących wpisów.").padding(6).frame(maxWidth: .infinity, alignment: .leading) }
                }
            }
        }
    }

    /// A foldable part of the form whose header still answers "how much is chosen here".
    private func section(_ key: String, title: String, summary: String, @ViewBuilder content: () -> some View) -> some View {
        let body = VStack(alignment: .leading, spacing: 14) { content() }.padding(.top, 6)
        return DisclosureGroup(isExpanded: expansion(key)) { body } label: {
            HStack(spacing: Space.row) { Text(title).sectionLabel(); Text(summary).rowMetadata().lineLimit(1) }
        }
    }
    private func expansion(_ key: String) -> Binding<Bool> {
        Binding(get: { (!query.isEmpty && key != "more") || !folded.contains(key) }, set: { open in
            var keys = folded
            if open { keys.remove(key) } else { keys.insert(key) }
            foldedStorage = keys.sorted().joined(separator: ",")
        })
    }
    private var folded: Set<String> { Set(foldedStorage.split(separator: ",").map(String.init)) }

    /// Ticking every skill carrying a tag is a one-off action. The tag itself is not stored, so
    /// removing it later never removes a skill behind the user's back.
    private func selectAllMenu(title: String, tags: [String], skillIDs: [Skill]) -> some View {
        Menu(title) {
            ForEach(tags.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }, id: \.self) { tag in
                Button("#\(tag)") {
                    selection.skillIDs = Array(Set(selection.skillIDs).union(skillIDs.filter { $0.tags.contains(tag) }.map(\.id))).sorted()
                }
            }
        }.fixedSize()
    }
    private func selectAllServerMenu(tags: [String]) -> some View {
        Menu("Zaznacz wszystkie z tagiem") {
            ForEach(tags.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }, id: \.self) { tag in
                Button("#\(tag)") {
                    selection.serverIDs = Array(Set(selection.serverIDs).union(servers.filter { ($0.tags ?? []).contains(tag) }.map(\.id))).sorted { $0.uuidString < $1.uuidString }
                }
            }
        }.fixedSize()
    }

    private var moreSummary: String {
        var parts: [String] = []
        let named = selection.docIDs.first.flatMap { id in docs.first { $0.id == id }?.name }
        parts.append("dokument: " + (named ?? "brak"))
        if let manageGitignore { parts.append(".gitignore: " + (manageGitignore.wrappedValue ? "tak" : "nie")) }
        return parts.joined(separator: " · ")
    }

    // MARK: Bindings into the selection
    //
    // The grids speak `Set`, the stored selection speaks sorted `Array` — sorted so that ticking two
    // boxes in a different order does not produce a different `selections.json`.

    private var serverIDsBinding: Binding<Set<UUID>> {
        Binding(get: { Set(selection.serverIDs) }, set: { selection.serverIDs = $0.sorted { $0.uuidString < $1.uuidString } })
    }
    private var pluginIDsBinding: Binding<Set<UUID>> { Binding(get: { Set(selection.claudePluginIDs ?? []) }, set: { selection.claudePluginIDs = $0.sorted { $0.uuidString < $1.uuidString } }) }
    private var pluginSection: some View {
        GroupBox("Lista") {
            CheckGrid(minimum: 190) { ForEach(claudePlugins) { item in Toggle(item.name, isOn: setBinding(item.id, in: pluginIDsBinding)).toggleStyle(.checkbox).help(item.plugin) } }.padding(6)
        }
    }
    private var hookIDsBinding: Binding<Set<UUID>> { Binding(get: { Set(selection.hookIDs ?? []) }, set: { selection.hookIDs = $0.sorted { $0.uuidString < $1.uuidString } }) }
    /// A project can hold exactly one `AGENTS.md`, so the stored list is at most one long.
    private var docBinding: Binding<String?> {
        Binding(get: { selection.docIDs.first }, set: { selection.docIDs = $0.map { [$0] } ?? [] })
    }

    @ViewBuilder private var docSection: some View {
        GroupBox(forMac ? "Dokument (instrukcje globalne)" : "Dokument (AGENTS.md)") {
            VStack(alignment: .leading, spacing: 8) {
                Picker("Dokument", selection: docBinding) {
                    Text("Brak").tag(String?.none)
                    ForEach(docs.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) { doc in Text(doc.name).tag(Optional(doc.id)) }
                }
                .help(forMac ? "Pełna treść trafia do ~/.claude/CLAUDE.md oraz AGENTS.md w ~/.codex, ~/.config/opencode i ~/.vibe — dla używanych narzędzi." : "Tekst trafia jako AGENTS.md, który czytają wszyscy klienci, także Claude Code.")
            }.padding(6)
        }
    }

    private func serverToggle(_ server: MCPServer) -> some View {
        Toggle(server.name, isOn: setBinding(server.id, in: serverIDsBinding)).toggleStyle(.checkbox)
    }
}
