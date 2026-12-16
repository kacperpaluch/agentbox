import SwiftUI
import SkillboxCore

/// A new project with its first choice, or an existing one's name and folder. An existing project's
/// choice is edited in the inspector; repeating the whole form here meant two places to change it.
struct ProjectEditor: View {
    @Environment(\.dismiss) private var dismiss
    let skills: [Skill]
    let servers: [MCPServer]
    let docs: [AgentDoc]
    var claudePlugins: [ClaudePluginDefinition] = []
    var hooks: [HookDefinition] = []
    let project: Project?
    /// What this project has attached today, passed back unchanged when only its name or folder
    /// changes.
    let initialSelection: AttachmentSelection
    /// Reports whether the save succeeded. The form closed on the click, so a rejected name or
    /// a vanished folder threw away everything the user had typed.
    let onSave: (Project, AttachmentSelection) async -> Bool
    @State private var saving = false
    @State private var name = ""
    @State private var path = ""
    @State private var selection = AttachmentSelection(tools: Tool.allCases)
    @State private var manageGitignore = false

    var body: some View {
        // The actions sit outside the ScrollView: this form is long enough that they used to scroll
        // out of reach, and a sheet taller than the window put them under the Dock entirely.
        VStack(spacing: 0) {
            ScrollView { VStack(alignment: .leading, spacing: 14) {
                Text(project == nil ? "Nowy projekt" : "Nazwa i folder").font(.title2.bold())
                TextField("Nazwa", text: $name)
                HStack { TextField("Folder projektu", text: $path); Button("Wybierz…") { chooseFolder() } }
                if project == nil {
                    AttachmentPicker(skills: skills, servers: servers, docs: docs, claudePlugins: claudePlugins, hooks: hooks, selection: $selection, manageGitignore: $manageGitignore)
                }
            }.padding(24) }
            SheetFooter {
                Button("Anuluj") { dismiss() }
                Button("Zapisz") { Task { if await save() { dismiss() } } }.buttonStyle(.borderedProminent).disabled(saving || name.isEmpty || path.isEmpty)
            }
        }
        .sheetFrame(width: 700, height: project == nil ? 640 : 260)
        .onAppear { load() }
    }

    private func load() {
        selection = initialSelection
        manageGitignore = project?.manageGitignore ?? true
        guard let project else { return }
        name = project.name; path = project.path
    }

    private func save() async -> Bool {
        saving = true; defer { saving = false }
        let saved = Project(
            id: project?.id ?? UUID(), name: name, path: path,
            tools: selection.tools, skillIDs: selection.skillIDs,
            manageGitignore: manageGitignore,
            rootID: project?.rootID, overridesRoot: project?.overridesRoot)
        return await onSave(saved, selection)
    }

    private func chooseFolder() { let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false; if panel.runModal() == .OK { path = panel.url?.path ?? path } }
}
