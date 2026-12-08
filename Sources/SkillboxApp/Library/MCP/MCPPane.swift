import SwiftUI
import SkillboxCore

/// The MCP-server half of the library. Search and the tag filter come from `LibraryView`.
struct MCPPane: View {
    let model: AppModel
    let search: String
    let selectedTag: String
    @State private var editingServer: MCPServer?
    @State private var serverToDuplicate: MCPServer?
    @State private var serverToDelete: MCPServer?
    /// Read while the dialog is open, so the question says how far the deletion reaches.
    @State private var usageForDeletion: UsageReport?
    /// Which import the sheet opens on; `nil` while it is closed.
    @State private var showImport = false
    /// The list's own selection (click, ⌘, ⇧). Return or a double click opens a single server, as in
    /// Finder; selecting several turns the bar into bulk actions.
    @State private var selected = Set<UUID>()
    private var checked: Set<UUID> { selected.intersection(model.mcp.servers.map(\.id)) }
    @State private var showBatchTags = false
    @State private var confirmBatchDelete = false
    private var existingTags: [String] { Array(Set(model.mcp.servers.flatMap { $0.tags ?? [] })).sorted() }
    private var filtered: [MCPServer] {
        model.mcp.servers
            .filter { libraryMatches(name: $0.name, id: $0.name, tags: $0.tags ?? [], search: search, selectedTag: selectedTag) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        VStack(spacing: 0) {
            actionBar
            if model.mcp.servers.isEmpty {
                ContentUnavailableView {
                    Label("Brak serwerów MCP", systemImage: "network")
                } description: {
                    Text("Wklej konfigurację, którą już masz — np. z ~/.claude.json albo README serwera — albo wypełnij formularz.")
                } actions: {
                    Button("Wklej JSON…") { showImport = true }.buttonStyle(.borderedProminent)
                    Button("Dodaj ręcznie…") { newServer() }
                }
                // Without it the empty pane took only its own height and the whole column, the
                // tab bar included, sank to the middle of the window.
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filtered.isEmpty {
                ContentUnavailableView("Nic nie pasuje", systemImage: "magnifyingglass", description: Text("Zmień wyszukiwanie albo wybrany tag."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(selection: $selected) {
                    ForEach(filtered) { server in
                        MCPServerRow(server: server, check: model.mcpCheck[server.name], usageKey: AnyHashable([AnyHashable(server.id), AnyHashable(server.tags), AnyHashable(model.selections)]), usage: { await model.usage(ofServer: server.id) }, onDetails: { editingServer = server }, onDuplicate: { serverToDuplicate = server }, onDelete: { serverToDelete = server })
                            .tag(server.id)
                    }
                }
                .contextMenu(forSelectionType: UUID.self) { ids in
                    if let server = server(in: ids) {
                        Button("Szczegóły…") { editingServer = server }
                        Button("Duplikuj…") { serverToDuplicate = server }
                        Divider()
                        Button("Usuń…", role: .destructive) { serverToDelete = server }
                    } else if ids.count > 1 {
                        Button("Dodaj tagi (\(ids.count))…") { selected = ids; showBatchTags = true }
                        Divider()
                        Button("Usuń zaznaczone (\(ids.count))…", role: .destructive) { selected = ids; confirmBatchDelete = true }
                    }
                } primaryAction: { ids in editingServer = server(in: ids) }
                .onDeleteCommand { if let server = server(in: checked) { serverToDelete = server } else if !checked.isEmpty { confirmBatchDelete = true } }
            }
        }
        .sheet(isPresented: $showImport) { MCPImportView(model: model) }
        .sheet(item: $editingServer) { server in MCPServerEditor(model: model, server: server, existingTags: existingTags) }
        .sheet(item: $serverToDuplicate) { server in MCPDuplicateView(model: model, server: server) }
        .sheet(isPresented: $showBatchTags) { BatchTagView(count: checked.count, existingTags: existingTags, noun: .server) { text in await model.addMCPServerTags(checked, text: text) } }
        .confirmationDialog("Usunąć serwer \(serverToDelete?.name ?? "")?", presenting: $serverToDelete) { serverToDelete in Button("Usuń", role: .destructive) { Task { await model.deleteMCPServer(serverToDelete.id) } }; Button("Anuluj", role: .cancel) {} } message: { _ in Text(serverToDelete.map { server in
            (usageForDeletion?.summary).map { "Używany przez: \($0). Serwer zostanie usunięty także z przypisań projektów." }
                ?? "Serwer \(server.name) nie jest przypisany do żadnego projektu."
        } ?? "Serwer zostanie usunięty także z bezpośrednich przypisań projektów.") }
        .confirmationDialog("Usunąć \(PolishNoun.server(checked.count))?", isPresented: $confirmBatchDelete) {
            Button("Usuń \(PolishNoun.server(checked.count))", role: .destructive) { let ids = checked; selected.removeAll(); Task { await model.deleteMCPServers(ids) } }
            Button("Anuluj", role: .cancel) {}
        } message: { Text("Serwery zostaną usunięte z biblioteki i przypisań projektów. Znikną z plików projektów przy kolejnej synchronizacji.") }
        .task(id: serverToDelete?.id) { usageForDeletion = serverToDelete.map { _ in UsageReport() }; if let serverToDelete { usageForDeletion = await model.usage(ofServer: serverToDelete.id) } }
    }

    // Same contextual-bar pattern as the Library: add actions when nothing is checked, a selection
    // bar the moment something is.
    private var addMenu: some View {
        Menu {
            Button { newServer() } label: { Label("Ręcznie…", systemImage: "square.and.pencil") }
            Button { showImport = true } label: { Label("Wklej JSON…", systemImage: "curlybraces") }
        } label: { Label("Dodaj serwer", systemImage: "plus") }
        .menuStyle(.borderedButton)
        .menuIndicator(.visible)
        .tint(.accentColor)
        .fixedSize()
    }

    private func newServer() { editingServer = MCPServer(name: "", transport: .stdio) }

    private var actionBar: some View {
        ActionBar {
            if checked.count < 2 {
                addMenu
            } else {
                Text("Wybrano \(checked.count)").rowMetadata()
                Button { showBatchTags = true } label: { Label("Dodaj tagi", systemImage: "tag") }.buttonStyle(.borderedProminent)
                Button(role: .destructive) { confirmBatchDelete = true } label: { Label("Usuń", systemImage: "trash") }.buttonStyle(.bordered).disabled(model.isWorking)
                Button("Odznacz") { selected.removeAll() }.buttonStyle(.bordered)
            }
            Spacer()
            Menu {
                Button("Sprawdź konfigurację") { Task { await model.checkMCPServers(live: false) } }
                Button("Sprawdź na żywo") { Task { await model.checkMCPServers(live: true) } }
                if model.mcpCheck.values.contains(where: { !($0.tools?.changes.isEmpty ?? true) }) {
                    Divider()
                    Button("Przyjmij obecne narzędzia serwerów") { Task { await model.checkMCPServers(live: true, acceptingTools: true) } }
                }
            } label: { Label("Sprawdź serwery", systemImage: "stethoscope") } primaryAction: { Task { await model.checkMCPServers(live: false) } }
            .menuStyle(.borderedButton)
            .fixedSize()
            .disabled(model.mcp.servers.isEmpty || model.isWorking)
            .help("Zmienne, programy, adresy i synchronizacja. „Na żywo” uruchamia serwery i liczy tokeny ich narzędzi.")
            Text(filtered.count == model.mcp.servers.count ? PolishNoun.server(model.mcp.servers.count) : "\(filtered.count) z \(model.mcp.servers.count)").rowMetadata()
        }
    }

    private func server(in ids: Set<UUID>) -> MCPServer? { ids.count == 1 ? model.mcp.servers.first { ids.contains($0.id) } : nil }

}
