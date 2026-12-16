import SwiftUI
import UniformTypeIdentifiers
import SkillboxCore

/// One checkbox list for both directions: what to put in an export file, and what to take from one.
private struct TransferChecklist: View {
    let items: [LibraryTransferItem]
    @Binding var selected: Set<String>

    private static func title(_ kind: LibraryTransferItem.Kind) -> String {
        switch kind {
        case .skill: "Skille"
        case .server: "Serwery MCP"
        case .doc: "Dokumenty"
        case .plugin: "Pluginy Claude"
        case .hook: "Hooki"
        }
    }

    var body: some View {
        List {
            ForEach(LibraryTransferItem.Kind.allCases, id: \.self) { kind in
                let group = items.filter { $0.kind == kind }
                if !group.isEmpty {
                    Section("\(Self.title(kind)) (\(group.count))") {
                        ForEach(group) { item in
                            Toggle(isOn: Binding(get: { selected.contains(item.id) }, set: { if $0 { selected.insert(item.id) } else { selected.remove(item.id) } })) {
                                HStack(spacing: 6) {
                                    Text(item.name).rowTitle()
                                    if item.exists { MetaBadge(text: selected.contains(item.id) ? "zastąpi obecny" : "już jest", tint: .orange) }
                                }
                            }.toggleStyle(.checkbox)
                        }
                    }
                }
            }
        }
    }
}

private extension LibraryTransferSelection {
    init(_ items: [LibraryTransferItem], selected: Set<String>) {
        func names(_ kind: LibraryTransferItem.Kind) -> [String] { items.filter { $0.kind == kind && selected.contains($0.id) }.map(\.name) }
        self.init(skills: names(.skill), servers: names(.server), docs: names(.doc), plugins: names(.plugin), hooks: names(.hook))
    }
}

struct LibraryExportView: View {
    @Environment(\.dismiss) private var dismiss
    let model: AppModel
    @State private var selected = Set<String>()
    @State private var error = ""

    private var items: [LibraryTransferItem] {
        model.skills.map { LibraryTransferItem(kind: .skill, name: $0.id) }
            + model.mcp.servers.map { LibraryTransferItem(kind: .server, name: $0.name) }.sorted { $0.name < $1.name }
            + model.docs.docs.map { LibraryTransferItem(kind: .doc, name: $0.id) }.sorted { $0.name < $1.name }
            + model.claudePluginLibrary.map { LibraryTransferItem(kind: .plugin, name: $0.name) }
            + model.hookLibrary.map { LibraryTransferItem(kind: .hook, name: $0.name) }
    }
    private var includesServers: Bool { items.contains { $0.kind == .server && selected.contains($0.id) } }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Eksport").font(.title2.bold())
                Text("Wybrane elementy trafią do jednego pliku .zip, który zaimportujesz na innym komputerze. Projekty i wybory Tego Maca zostają tutaj.").rowMetadata()
                if !error.isEmpty { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).textSelection(.enabled) }
                if items.isEmpty { ContentUnavailableView("Biblioteka jest pusta", systemImage: "tray", description: Text("Nie ma czego eksportować.")) }
                else { TransferChecklist(items: items, selected: $selected) }
                if includesServers {
                    Label("Plik będzie zawierał wartości MCP (także tokeny) zwykłym tekstem. Przenieś go bezpośrednio i usuń po imporcie.", systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
                }
            }.padding(24)
            SheetFooter {
                Button("Zaznacz wszystkie") { selected = Set(items.map(\.id)) }.disabled(items.isEmpty)
                Button("Wyczyść") { selected.removeAll() }.disabled(selected.isEmpty)
                Button("Anuluj") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Zapisz…") { save() }.buttonStyle(.borderedProminent).disabled(selected.isEmpty || model.isWorking)
            }
        }
        .sheetFrame(width: 600, height: 620)
    }

    private func save() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.zip]
        panel.nameFieldStringValue = "Agentbox-eksport-\(Date.now.formatted(.iso8601.year().month().day())).zip"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let selection = LibraryTransferSelection(items, selected: selected)
        Task {
            error = ""
            if await model.exportLibrary(selection, to: url) { dismiss() } else { error = model.message }
        }
    }
}

struct LibraryImportView: View {
    @Environment(\.dismiss) private var dismiss
    let model: AppModel
    let file: URL
    let contents: LibraryExportContents
    @State private var selected: Set<String>
    @State private var error = ""

    init(model: AppModel, file: URL, contents: LibraryExportContents) {
        self.model = model; self.file = file; self.contents = contents
        // What the library already has stays as it is unless the user ticks it.
        _selected = State(initialValue: Set(contents.items.filter { !$0.exists }.map(\.id)))
    }

    private var replacing: Int { contents.items.filter { $0.exists && selected.contains($0.id) }.count }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Import").font(.title2.bold())
                Text("\(file.lastPathComponent) — eksport z \(contents.createdAt.formatted(date: .abbreviated, time: .shortened)), Agentbox \(contents.applicationVersion). Elementy oznaczone „już jest” są pomijane, chyba że je zaznaczysz.").rowMetadata()
                if !error.isEmpty { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).textSelection(.enabled) }
                if contents.items.isEmpty { ContentUnavailableView("Plik jest pusty", systemImage: "tray", description: Text("Nie ma czego importować.")) }
                else { TransferChecklist(items: contents.items, selected: $selected) }
                if replacing > 0 {
                    Label("Zaznaczone elementy, które już są w bibliotece, zostaną zastąpione wersją z pliku (\(PolishNoun.item(replacing))). Projekty, które ich używają, dostaną nową wersję przy synchronizacji.", systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
                }
            }.padding(24)
            SheetFooter {
                Button("Zaznacz wszystkie") { selected = Set(contents.items.map(\.id)) }.disabled(contents.items.isEmpty)
                Button("Wyczyść") { selected.removeAll() }.disabled(selected.isEmpty)
                Button("Anuluj") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Importuj \(selected.count)") {
                    let selection = LibraryTransferSelection(contents.items, selected: selected)
                    Task {
                        error = ""
                        if await model.importLibrary(from: file, selection: selection) { dismiss() } else { error = model.message }
                    }
                }.buttonStyle(.borderedProminent).disabled(selected.isEmpty || model.isWorking)
            }
        }
        .sheetFrame(width: 600, height: 620)
    }
}

/// The `Eksport i import` box in `Ustawienia → Backup i odzyskiwanie`.
struct LibraryTransferCard: View {
    let model: AppModel
    @State private var exporting = false
    @State private var importing: (file: URL, contents: LibraryExportContents)?

    var body: some View {
        GroupBox("Eksport i import") {
            VStack(alignment: .leading, spacing: Space.section - 2) {
                Text("Przenieś wybrane skille, serwery MCP, dokumenty, pluginy i hooki na inny komputer jednym plikiem. Tagi i źródła Git skilli przechodzą razem z nimi.").rowMetadata()
                HStack {
                    Button("Eksportuj…") { exporting = true }
                    Button("Importuj…") { chooseFile() }
                }.disabled(model.isWorking)
            }.padding(Space.row).frame(maxWidth: .infinity, alignment: .leading)
        }
        .sheet(isPresented: $exporting) { LibraryExportView(model: model) }
        .sheet(isPresented: Binding(get: { importing != nil }, set: { if !$0 { importing = nil } })) {
            if let importing { LibraryImportView(model: model, file: importing.file, contents: importing.contents) }
        }
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.zip]
        panel.prompt = "Wybierz"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { if let contents = await model.inspectLibraryExport(url) { importing = (url, contents) } }
    }
}
