import SwiftUI
import SkillboxCore

/// The project's choice, edited where its result is shown. Nothing is written until `Zapisz`: a
/// checkbox click that rewrote the library and recomputed every status would make the list jump
/// under the cursor, and a half-made choice is not one the user asked to store.
struct ProjectAttachmentsSection: View {
    let model: AppModel
    let project: Project
    @State private var saving = false
    private var target: SelectionTarget { .project(project.id) }
    private var isDirty: Bool { model.isDirty(target) }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.section) {
                    AttachmentPicker(skills: model.skills, servers: model.mcp.servers, docs: model.docs.docs, claudePlugins: model.claudePluginLibrary, hooks: model.hookLibrary, selection: Binding(get: { model.draftSelection(for: target) }, set: { model.edit(target, to: $0) }),
                                     manageGitignore: Binding(get: { model.draftGitignore(for: project.id) }, set: { model.editGitignore(project.id, to: $0) }))
                }
                .padding(Space.page)
            }
            // Pinned, so a change made at the top of a long form can be saved without scrolling.
            SheetFooter {
                if isDirty { Text("Niezapisane zmiany").rowMetadata() }
                Button("Przywróć") { model.discardDraft(target) }.disabled(!isDirty || saving)
                Button("Zapisz") {
                    Task {
                        saving = true; defer { saving = false }
                        await model.saveDraft(target, named: project.name)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!isDirty || saving || model.isWorking)
            }
        }
    }
}
