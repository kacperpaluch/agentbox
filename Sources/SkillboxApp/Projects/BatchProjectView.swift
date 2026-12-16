import SwiftUI
import SkillboxCore

struct BatchProjectView: View {
    @Environment(\.dismiss) private var dismiss
    let skills: [Skill]; let servers: [MCPServer]; let docs: [AgentDoc]; let existingProjects: [Project]; let existingRoots: [ProjectRoot]
    let claudePlugins: [ClaudePluginDefinition]
    var hooks: [HookDefinition] = []
    let initialSelection: AttachmentSelection
    /// See `ProjectEditor.onSave`.
    let onSave: (BatchProjectRequest) async -> Bool
    @State private var saving = false
    @State private var root = ""; @State private var folders: [URL] = []; @State private var selectedFolders = Set<String>()
    @State private var selection = AttachmentSelection(tools: Tool.allCases); @State private var manageGitignore = true; @State private var scanError = ""
    @State private var watchesNewFolders = true; @State private var onlyFutureFolders = true; @State private var rootName = ""
    private var existingPaths: Set<String> { Set(existingProjects.map { URL(fileURLWithPath: $0.path).standardizedFileURL.path }) }
    private var availableFolders: [URL] { folders.filter { !existingPaths.contains($0.standardizedFileURL.path) } }
    private var rootAlreadyAdded: Bool { !root.isEmpty && existingRoots.contains { URL(fileURLWithPath: $0.path).standardizedFileURL.path == URL(fileURLWithPath: root).standardizedFileURL.path } }
    private var rootNameTaken: Bool { existingRoots.contains { $0.name.caseInsensitiveCompare(rootName) == .orderedSame } }

    var body: some View { VStack(spacing: 0) { ScrollView { VStack(alignment: .leading, spacing: 14) {
        Text("Dodaj wiele projektów").font(.title2.bold())
        Text("Wybór poniżej kopiuje się do każdego zaznaczonego projektu. Folder jest tylko grupą na liście — późniejsze zmiany robi się zbiorczo na zaznaczonych projektach.").foregroundStyle(.secondary)
        HStack { TextField("Folder nadrzędny", text: $root); Button("Wybierz…") { chooseRoot() } }
        if !scanError.isEmpty { Label(scanError, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
        if rootAlreadyAdded { Label("Ten folder jest już dodany jako nadrzędny. Otwórz go na liście projektów.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
        GroupBox("Folder") { VStack(alignment: .leading, spacing: 6) {
            TextField("Nazwa folderu", text: $rootName)
            if rootNameTaken { Text("Folder o tej nazwie już istnieje.").font(.caption).foregroundStyle(.orange) }
            Toggle("Pytaj, gdy w folderze pojawi się nowy podfolder", isOn: $watchesNewFolders).toggleStyle(.checkbox)
            Toggle("Pytaj tylko o podfoldery, które pojawią się od teraz", isOn: $onlyFutureFolders).toggleStyle(.checkbox).disabled(!watchesNewFolders)
                .help("Odznaczone podfoldery z listy poniżej zostaną uznane za znane, więc Agentbox nie zapyta o nie ponownie")
        }.padding(6) }
        GroupBox("Podfoldery") { VStack(alignment: .leading, spacing: 7) {
            if folders.isEmpty { Text("Wybierz folder, aby znaleźć projekty.").foregroundStyle(.secondary) }
            else {
                HStack {
                    Button("Zaznacz dostępne") { selectedFolders = Set(availableFolders.map(\.path)) }
                    Button("Wyczyść") { selectedFolders.removeAll() }
                    Spacer()
                    Text("Wybrano \(selectedFolders.count)").foregroundStyle(.secondary)
                }
                ForEach(folders, id: \.path) { folder in
                    let exists = existingPaths.contains(folder.standardizedFileURL.path)
                    Toggle(isOn: folderBinding(folder)) {
                        HStack {
                            Image(systemName: "folder"); Text(folder.lastPathComponent); Spacer()
                            if exists { Text("już dodany").font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                    .toggleStyle(.checkbox).disabled(exists)
                }
            }
        }.padding(6) }.frame(maxHeight: 230)
        AttachmentPicker(skills: skills, servers: servers, docs: docs, claudePlugins: claudePlugins, hooks: hooks, selection: $selection, manageGitignore: $manageGitignore)
    }.padding(24) }
    // Pinned below the scrolling form, so the action stays reachable on any display.
    SheetFooter {
        Button("Anuluj") { dismiss() }
        Button("Dodaj folder i \(PolishNoun.project(selectedFolders.count))") { Task { if await save() { dismiss() } } }.buttonStyle(.borderedProminent).disabled(saving || saveDisabled)
    } }.sheetFrame(width: 760, height: 640).onAppear { selection = initialSelection } }

    private var saveDisabled: Bool {
        if rootAlreadyAdded { return true }
        return root.isEmpty || rootName.isEmpty || rootNameTaken
    }

    private func chooseRoot() {
        let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        root = url.path; rootName = url.lastPathComponent
        do {
            folders = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
                .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
                .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
            selectedFolders = Set(availableFolders.map(\.path)); scanError = ""
        } catch { folders = []; selectedFolders = []; scanError = error.localizedDescription }
    }
    private func folderBinding(_ folder: URL) -> Binding<Bool> { Binding(get: { selectedFolders.contains(folder.path) }, set: { if $0 { selectedFolders.insert(folder.path) } else { selectedFolders.remove(folder.path) } }) }

    private func save() async -> Bool {
        saving = true; defer { saving = false }
        let chosen = availableFolders.filter { selectedFolders.contains($0.path) }
        let folder = ProjectRoot(name: rootName, path: root, watchesNewFolders: watchesNewFolders)
        return await onSave(BatchProjectRequest(root: folder, folders: chosen.map(\.path), selection: selection, manageGitignore: manageGitignore, treatingExistingAsKnown: onlyFutureFolders))
    }
}
