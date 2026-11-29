import SwiftUI
import SkillboxCore

/// A folder row in the inspector: what the group is and the one thing a folder is opened for.
struct GroupInspector: View {
    let model: AppModel
    let group: ProjectGroup
    let perform: (ProjectRowAction) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.section) {
            Label(group.name, systemImage: group.root == nil ? "folder" : "folder.badge.gearshape").font(.title3.bold())
            Text(group.path).rowMetadata().lineLimit(2).truncationMode(.middle).textSelection(.enabled)
            Text(summary).font(.callout)
            HStack {
                Button("Synchronizuj grupę…") { perform(.syncGroup(group)) }.disabled(group.projects.isEmpty || model.isWorking)
                if let root = group.root { Button("Folder…") { perform(.rootSettings(root)) } }
            }
            Spacer()
        }
        .padding(Space.page)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var summary: String { "\(PolishNoun.project(group.projects.count)) w grupie." }
}
