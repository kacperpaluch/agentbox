import SwiftUI
import SkillboxCore

/// Titled grid of skill checkboxes — the same visual language everywhere skills are selected:
/// projects, batch add, bulk edit and the Mac. A selection is a plain list of ids.
struct SkillCheckGrid: View {
    let title: String
    let skills: [Skill]
    @Binding var selection: AttachmentSelection
    var emptyText = "Biblioteka jest pusta."
    var body: some View {
        GroupBox(title) {
            if skills.isEmpty { Text(emptyText).foregroundStyle(.secondary).padding(6).frame(maxWidth: .infinity, alignment: .leading) }
            else {
                CheckGrid(minimum: 190) {
                    ForEach(skills.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) { skill in
                        Toggle(skill.name, isOn: setBinding(skill.id, in: Binding(
                            get: { Set(selection.skillIDs) },
                            set: { selection.skillIDs = $0.sorted() }
                        ))).toggleStyle(.checkbox)
                    }
                }.padding(6)
            }
        }
    }
}
