import SwiftUI
import SkillboxCore

/// The bulk edit: one form for several selected projects, saved to each of them in one write. It
/// replaces what folder inheritance used to do — a change made once and applied where it is meant,
/// without a hidden shared record.
struct BatchEditView: View {
    @Environment(\.dismiss) private var dismiss
    let model: AppModel
    let projects: [Project]
    @State private var selection = AttachmentSelection()
    @State private var manageGitignore = false
    @State private var saving = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Wybór dla \(PolishNoun.project(projects.count))").font(.title2.bold())
                    Text(projects.prefix(12).map(\.name).joined(separator: ", ") + (projects.count > 12 ? " i \(projects.count - 12) więcej" : ""))
                        .font(.callout).foregroundStyle(.secondary)
                    Text("Ten sam wybór trafi do każdego z zaznaczonych projektów. Zapisuje się jednym krokiem, ze snapshotem biblioteki.")
                        .font(.caption).foregroundStyle(.secondary)
                    AttachmentPicker(skills: model.skills, servers: model.mcp.servers, docs: model.docs.docs, claudePlugins: model.claudePluginLibrary, selection: $selection, manageGitignore: $manageGitignore)
                }.padding(24)
            }
            SheetFooter {
                Button("Anuluj") { dismiss() }
                Button("Zapisz dla \(projects.count)") {
                    Task {
                        saving = true; defer { saving = false }
                        if await model.saveAttachments(selection, manageGitignore: manageGitignore, for: projects) { dismiss() }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(saving || projects.isEmpty || model.isWorking)
            }
        }
        .sheetFrame(width: 760, height: 680)
        .onAppear {
            var initial = projects.first.map { model.selection(for: .project($0.id)) } ?? AttachmentSelection(tools: model.enabledTools)
            if initial.tools.isEmpty { initial.tools = model.enabledTools }
            selection = initial
            manageGitignore = projects.first?.manageGitignore ?? false
        }
    }
}
