import SwiftUI
import SkillboxCore

/// The actions of one row, as menu items.
struct ProjectRowMenu: View {
    let row: ProjectTableRow
    let isMissing: Bool
    let perform: (ProjectRowAction) -> Void

    var body: some View {
        if row.isMac {
            Button("Pokaż w inspektorze") { perform(.inspectMac) }
        } else if let project = row.project {
            Button("Synchronizuj…") { perform(.sync(project)) }.disabled(isMissing)
            Button("Pokaż w inspektorze") { perform(.inspect(project)) }
            Button("Nazwa i folder…") { perform(.edit(project)) }
            Button("Przejmij z projektu…") { perform(.adopt(project)) }
            Divider()
            Button("Usuń projekt…", role: .destructive) { perform(.delete(project)) }
        } else if let root = row.group.root {
            Button("Synchronizuj grupę…") { perform(.syncGroup(row.group)) }.disabled(row.group.projects.isEmpty)
            Button("Folder…") { perform(.rootSettings(root)) }
            Divider()
            // The projects stay; only the grouping and the watch go.
            Button("Przestań grupować…", role: .destructive) { perform(.ungroup(root)) }
        } else {
            Button("Synchronizuj grupę…") { perform(.syncGroup(row.group)) }.disabled(row.group.projects.isEmpty)
        }
    }
}
