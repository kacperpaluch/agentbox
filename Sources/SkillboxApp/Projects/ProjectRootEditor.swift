import SwiftUI
import SkillboxCore

/// A folder's identity and watch. Since 0.47.0 a folder owns no attachments — its projects keep
/// their own selections, so this form is deliberately short.
struct ProjectRootEditor: View {
    @Environment(\.dismiss) private var dismiss
    let root: ProjectRoot
    /// See `ProjectEditor.onSave`.
    let onSave: (ProjectRoot) async -> Bool
    @State private var saving = false
    @State private var name = ""
    @State private var watchesNewFolders = true
    @State private var ignoredPaths: [String] = []

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Folder").font(.title2.bold())
                TextField("Nazwa", text: $name)
                Text(root.path).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                GroupBox("Nowe podfoldery") {
                    VStack(alignment: .leading, spacing: 6) {
                        Toggle("Pytaj, gdy w tym folderze pojawi się nowy podfolder", isOn: $watchesNewFolders).toggleStyle(.checkbox)
                        Text("Agentbox zaproponuje dodanie nowego podfolderu jako projektu. Każdy projekt ma własny wybór skilli, serwerów i dokumentów.").font(.caption).foregroundStyle(.secondary)
                        if !ignoredPaths.isEmpty {
                            HStack {
                                Text("Pominięte podfoldery: \(ignoredPaths.count)").font(.caption).foregroundStyle(.secondary)
                                Button("Przywróć pominięte") { ignoredPaths = [] }.controlSize(.small)
                            }
                            Text(ignoredPaths.map { URL(fileURLWithPath: $0).lastPathComponent }.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }.padding(6)
                }
                Spacer()
            }.padding(24)
            SheetFooter {
                Button("Anuluj") { dismiss() }
                Button("Zapisz") { Task { if await save() { dismiss() } } }.buttonStyle(.borderedProminent).disabled(saving || name.isEmpty)
            }
        }
        .sheetFrame(width: 520, height: 320)
        .onAppear {
            name = root.name
            watchesNewFolders = root.watchesNewFolders; ignoredPaths = root.ignoredPaths
        }
    }

    private func save() async -> Bool {
        saving = true; defer { saving = false }
        let updated = ProjectRoot(id: root.id, name: name, path: root.path, watchesNewFolders: watchesNewFolders, ignoredPaths: ignoredPaths)
        return await onSave(updated)
    }
}
