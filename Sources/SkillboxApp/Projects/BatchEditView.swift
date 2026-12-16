import SwiftUI
import SkillboxCore

/// The bulk edit: one form for several selected projects, saved to each of them in one write. It
/// replaces what folder inheritance used to do — a change made once and applied where it is meant,
/// without a hidden shared record.
///
/// The form starts from what every project already has, and only what the user ticks or unticks
/// against that start reaches the projects. Writing one whole choice to all of them replaced what
/// each had of its own.
struct BatchEditView: View {
    @Environment(\.dismiss) private var dismiss
    let model: AppModel
    let projects: [Project]
    @State private var start = AttachmentSelection()
    @State private var selection = AttachmentSelection()
    @State private var manageGitignore = false
    @State private var gitignoreChanged = false
    @State private var saving = false

    private var gitignoreMixed: Bool { Set(projects.map { $0.manageGitignore ?? false }).count > 1 }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Zmiana dla \(PolishNoun.projectGenitive(projects.count))").font(.title2.bold())
                    Text(projects.prefix(12).map(\.name).joined(separator: ", ") + (projects.count > 12 ? " i \(projects.count - 12) więcej" : ""))
                        .font(.callout).foregroundStyle(.secondary)
                    Text("Zaznaczone jest to, co mają wszystkie projekty. Zaznaczenie dodaje element do każdego z nich, odznaczenie usuwa go z każdego; resztę wyboru każdy projekt zachowuje. Dokument zmienia się tylko wtedy, gdy wybierzesz inny.")
                        .font(.caption).foregroundStyle(.secondary)
                    if gitignoreMixed && !gitignoreChanged {
                        Text("Projekty mają różne ustawienie .gitignore — zostanie bez zmian, dopóki go nie przełączysz.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    AttachmentPicker(skills: model.skills, servers: model.mcp.servers, docs: model.docs.docs, claudePlugins: model.claudePluginLibrary, hooks: model.hookLibrary, selection: $selection, manageGitignore: gitignoreBinding)
                }.padding(24)
            }
            SheetFooter {
                Button("Anuluj") { dismiss() }
                Button("Zapisz dla \(PolishNoun.projectGenitive(projects.count))") {
                    Task {
                        saving = true; defer { saving = false }
                        if await model.saveBulkEdit(from: start, to: selection, manageGitignore: gitignoreChanged ? manageGitignore : nil, for: projects) { dismiss() }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(saving || projects.isEmpty || model.isWorking)
            }
        }
        .sheetFrame(width: 760, height: 680)
        .onAppear {
            var initial = model.bulkEditStart(for: projects)
            if initial.tools.isEmpty { initial.tools = model.enabledTools }
            start = initial
            selection = initial
            manageGitignore = !projects.isEmpty && projects.allSatisfy { $0.manageGitignore == true }
        }
    }

    /// Switching the box is the only thing that changes `.gitignore`; leaving it alone keeps each
    /// project's own setting, which may differ.
    private var gitignoreBinding: Binding<Bool> {
        Binding(get: { manageGitignore }, set: { manageGitignore = $0; gitignoreChanged = true })
    }
}
