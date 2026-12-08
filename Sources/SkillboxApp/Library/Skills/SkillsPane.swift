import SwiftUI
import SkillboxCore

/// The skills half of the library. Search and the tag filter come from `LibraryView`, which owns them
/// for all three kinds; grouping and sorting stay here, because only skills have a repository to be
/// grouped by.
struct SkillsPane: View {
    @Bindable var model: AppModel; @Binding var showGit: Bool
    let search: String
    let selectedTag: String
    @State private var showNewSkill = false
    /// The list's own selection: click, ⌘ and ⇧ work as everywhere on the Mac. One skill opens in the
    /// detail; several turn the detail and the bar into bulk actions. `model.selection` keeps the one
    /// skill whose text is loaded.
    @State private var selected = Set<String>()
    private var checked: Set<String> { selected.intersection(model.skills.map(\.id)) }
    /// Group names, one per line. Groups start open — a list of closed groups looked empty — and stay
    /// the way they were left between launches.
    @AppStorage("AgentboxCollapsedSkillGroups") private var collapsedStorage = ""
    private var collapsed: Set<String> {
        get { Set(collapsedStorage.split(separator: "\n").map(String.init)) }
        nonmutating set { collapsedStorage = newValue.sorted().joined(separator: "\n") }
    }
    @State private var showBatchTags = false
    @State private var confirmBatchDelete = false
    @State private var sortOrder = [KeyPathComparator(\SkillTableRow.name)]
    var tags: [String] { Array(Set(model.skills.flatMap(\.tags))).sorted() }
    var filtered: [Skill] {
        model.skills
            .filter { libraryMatches(name: $0.name, id: $0.id, tags: $0.tags, content: model.skillTexts[$0.id]?.text, search: search, selectedTag: selectedTag) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
    /// Skills are grouped by the repository they came from — `właściciel/repo` — because that is the
    /// only grouping that says where an update comes from. Local skills sit in one group.
    var groups: [SkillGroup] {
        Dictionary(grouping: filtered) { $0.source.repositoryName ?? "Lokalne" }
            .map { SkillGroup(name: $0.key, skills: $0.value) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                actionBar
                if !model.unregisteredSkills.isEmpty { unregisteredBanner }
                if model.skills.isEmpty && model.unregisteredSkills.isEmpty { emptyLibrary } else { skillList }
            }
            // Both panes fill the height: without it an empty detail let the list shrink to its own
            // height and float in the middle, pushing the detail off the right edge.
            .frame(minWidth: 410, idealWidth: 480, maxHeight: .infinity)
            if checked.count > 1 {
                bulkDetail
            } else if let id = model.selection, let skill = model.skills.first(where: { $0.id == id }) {
                SkillDetail(model: model, skill: skill)
            } else {
                ContentUnavailableView("Wybierz skill", systemImage: "text.book.closed")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear { if let id = model.selection { selected = [id] } }
        .onChange(of: selected) {
            // A header row is not a skill; picking one keeps the skill that was open.
            if checked.count == 1, let id = checked.first, id != model.selection { model.selection = id }
        }
        .onChange(of: model.selection) { previous, current in
            if let current, checked.count < 2, !selected.contains(current) { selected = [current] }
            // A click on a group header selects no skill (nil, or the header's row id). Keep the skill
            // that was open instead of emptying the detail; a deleted skill is not restored.
            let isSkill: (String?) -> Bool = { id in model.skills.contains { $0.id == id } }
            if !isSkill(current), isSkill(previous) { model.selection = previous; return }
            Task { await model.loadMarkdown() }
        }
        .sheet(isPresented: $showBatchTags) { BatchTagView(count: checked.count, existingTags: tags) { text in await model.addTags(checked, text: text) } }
        .sheet(isPresented: $showNewSkill) { NewSkillView(existingTags: tags, existingIDs: Set(model.skills.map(\.id))) { draft in await model.createSkill(draft) } }
        .confirmationDialog("Usunąć \(PolishNoun.skill(checked.count))?", isPresented: $confirmBatchDelete) {
            Button("Usuń \(PolishNoun.skill(checked.count))", role: .destructive) {
                let ids = checked
                selected.removeAll()
                Task { await model.deleteSkills(ids) }
            }
            Button("Anuluj", role: .cancel) {}
        } message: {
            Text("Skille zostaną usunięte z biblioteki i przypisań projektów. Znikną z folderów projektów przy kolejnej synchronizacji. Przez 7 dni przywrócisz je w Ustawieniach → Backup i odzyskiwanie → Kosz.")
        }
    }

    /// A skill saved straight into the library folder — by an assistant, an editor, Finder — is not
    /// in the catalog until someone adds it. Offered here instead of registered on the spot, because
    /// the folder may still be in the middle of being written.
    private var unregisteredBanner: some View {
        let ready = model.unregisteredSkills.filter { $0.problem == nil }
        let blocked = model.unregisteredSkills.filter { $0.problem != nil }
        return HStack(alignment: .top, spacing: Space.section - 2) {
            Image(systemName: "sparkle.magnifyingglass").foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(model.unregisteredSkills.count == 1 ? "Nowy skill w folderze biblioteki" : "Nowe skille w folderze biblioteki: \(model.unregisteredSkills.count)").font(.callout.weight(.medium))
                if !ready.isEmpty { Text(ready.map(\.id).joined(separator: ", ")).rowMetadata().lineLimit(2) }
                ForEach(blocked) { item in
                    Label("\(item.id): \(item.problem ?? "")", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange).lineLimit(2).textSelection(.enabled)
                }
            }
            Spacer()
            if !ready.isEmpty {
                Button(ready.count == 1 ? "Dodaj do biblioteki" : "Dodaj \(ready.count) do biblioteki") { Task { await model.registerUnregisteredSkills() } }
                    .buttonStyle(.borderedProminent).disabled(model.isWorking)
            }
        }
        .padding(.horizontal, Space.page).padding(.vertical, Space.row + 2)
        .background(.quaternary.opacity(0.4))
    }

    /// A first start: the three ways people already keep skills, instead of an empty list.
    private var emptyLibrary: some View {
        ContentUnavailableView {
            Label("Biblioteka jest pusta", systemImage: "square.grid.2x2")
        } description: {
            Text("Dodaj skille, które już masz — folder z SKILL.md albo całe repozytorium Git — albo napisz własny. Potem przypiszesz je projektom.")
        } actions: {
            Button("Dodaj skill z folderu na dysku…") { chooseSkill() }.buttonStyle(.borderedProminent)
            Button("Zaimportuj z repozytorium Git…") { showGit = true }
            Button("Napisz własny…") { showNewSkill = true }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Several skills selected: what can be done to all of them at once.
    private var bulkDetail: some View {
        ContentUnavailableView {
            Label("Wybrano \(PolishNoun.skill(checked.count))", systemImage: "square.stack.3d.up")
        } description: {
            Text(model.skills.filter { checked.contains($0.id) }.map(\.name).sorted().prefix(12).joined(separator: ", "))
        } actions: {
            Button { showBatchTags = true } label: { Label("Dodaj tagi", systemImage: "tag") }.buttonStyle(.borderedProminent)
            Button(role: .destructive) { confirmBatchDelete = true } label: { Label("Usuń…", systemImage: "trash") }.disabled(model.isWorking)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // One row instead of two stacked toolbars: the add actions swap for a selection bar the moment
    // several skills are selected (the Mail/Finder pattern), and filtering lives in the same row as
    // the running total instead of a separate bar with its own background underneath it.
    private var actionBar: some View {
        ActionBar {
            if checked.count < 2 {
                Menu {
                    Button { showGit = true } label: { Label("Z repozytorium Git…", systemImage: "arrow.down.circle") }
                    Button { chooseSkill() } label: { Label("Z folderu na dysku…", systemImage: "folder.badge.plus") }
                    Divider()
                    Button { showNewSkill = true } label: { Label("Napisz własny…", systemImage: "square.and.pencil") }
                } label: {
                    Label("Dodaj skill", systemImage: "plus")
                }
                .menuStyle(.borderedButton)
                .menuIndicator(.visible)
                .tint(.accentColor)
            } else {
                Text("Wybrano \(checked.count)").rowMetadata()
                Button { showBatchTags = true } label: { Label("Dodaj tagi", systemImage: "tag") }.buttonStyle(.borderedProminent)
                Button(role: .destructive) { confirmBatchDelete = true } label: { Label("Usuń", systemImage: "trash") }.buttonStyle(.bordered)
                    .disabled(model.isWorking)
                Button("Odznacz") { selected = model.selection.map { [$0] } ?? [] }.buttonStyle(.bordered)
            }
            Spacer()
            Button { Task { await model.checkUpdates() } } label: {
                Label("Sprawdź aktualizacje", systemImage: "arrow.triangle.2.circlepath")
            }
            .buttonStyle(.bordered)
            .disabled(model.isWorking)
            if !model.updateAvailable.isEmpty {
                Button { Task { await model.updateAllAvailable() } } label: {
                    Label("Aktualizuj \(model.updateAvailable.count)", systemImage: "arrow.down.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .disabled(model.isWorking)
                .help("Pobierz wszystkie wykryte aktualizacje skilli")
            }
            Text("\(filtered.count) z \(model.skills.count)").rowMetadata()
        }
    }

    /// Rows of the table: a header per repository with its skills under it, each group sorted by
    /// the column the user picked. Collapsing a group leaves its rows out.
    private var tableGroups: [(header: SkillTableRow, rows: [SkillTableRow])] {
        groups.map { group in
            let rows = group.skills.map { SkillTableRow(skill: $0, in: group, overview: model.skillOverviews[$0.id], usage: model.skillUsage[$0.id]) }
            return (SkillTableRow(group: group), rows.sorted(using: sortOrder))
        }
    }

    private var skillList: some View {
        // A table, like `Projekty`: one line per skill and sortable columns for where it goes, how
        // often it is used and what it costs. Two-line rows showed eleven of seventy skills.
        Table(of: SkillTableRow.self, selection: $selected, sortOrder: $sortOrder) {
            TableColumn("Skill", value: \.name) { row in
                if let skill = row.skill {
                    SkillNameCell(skill: skill, matchedInContent: !search.isEmpty && !libraryNameMatches(name: skill.name, id: skill.id, tags: skill.tags, search: search))
                } else { groupHeader(row.group) }
            }
            .width(min: 180, ideal: 260)
            TableColumn("Projekty", value: \.places) { row in
                if row.skill != nil { Text(row.places == 0 ? "—" : "\(row.places)").monospacedDigit().foregroundStyle(row.places == 0 ? .tertiary : .primary) }
            }
            .width(min: 54, ideal: 64)
            TableColumn("Użycie 30 dni", value: \.uses) { row in
                if row.skill != nil { Text(row.uses == 0 ? "—" : "\(row.uses)").monospacedDigit().foregroundStyle(row.uses == 0 ? .tertiary : .primary) }
            }
            .width(min: 70, ideal: 88)
            TableColumn("Tokeny", value: \.tokens) { row in
                if row.skill != nil { Text("\(row.tokens)").monospacedDigit().foregroundStyle(.secondary) }
            }
            .width(min: 50, ideal: 58)
            TableColumn("Stan", value: \.issues) { row in
                if let skill = row.skill { SkillStateCell(skill: skill, updateAvailable: model.updateAvailable.contains(skill.id), overview: model.skillOverviews[skill.id], skillsDirectory: skillsDirectory) }
            }
            .width(min: 110, ideal: 150)
        } rows: {
            ForEach(tableGroups, id: \.header.id) { entry in
                DisclosureTableRow(entry.header, isExpanded: expansion(entry.header.group.name)) {
                    ForEach(entry.rows) { TableRow($0) }
                }
            }
        }
        .onDeleteCommand { if !checked.isEmpty { confirmBatchDelete = true } }
    }

    private var skillsDirectory: URL { URL(fileURLWithPath: model.rootPath).appending(path: "skills") }
    private func expansion(_ name: String) -> Binding<Bool> {
        Binding(get: { isExpanded(name) }, set: { open in if open { collapsed.remove(name) } else { collapsed.insert(name) } })
    }

    private func groupHeader(_ group: SkillGroup) -> some View {
        HStack(spacing: Space.tight + 2) {
            Toggle("Zaznacz grupę \(group.name)", isOn: groupCheckBinding(group.skills)).labelsHidden().toggleStyle(.checkbox)
                .help("Zaznacz całą grupę")
            Image(systemName: "shippingbox").foregroundStyle(.tint)
            groupTitle(group.name)
            Text("\(group.skills.count)").rowMetadata()
            let updates = group.skills.count { model.updateAvailable.contains($0.id) }
            if updates > 0 { MetaBadge(text: "\(updates) aktualizacji", tint: .orange) }
        }
    }

    /// `owner/repo` with the owner dimmed, so `anthropics/skills` reads as a repository called
    /// `skills` and the owner tells it apart from others of that name.
    @ViewBuilder private func groupTitle(_ name: String) -> some View {
        if let slash = name.firstIndex(of: "/") {
            (Text(name[...slash]).foregroundStyle(.secondary) + Text(name[name.index(after: slash)...])).sectionLabel()
        } else {
            Text(name).sectionLabel()
        }
    }

    private func groupCheckBinding(_ skills: [Skill]) -> Binding<Bool> { let ids = Set(skills.map(\.id)); return Binding(get: { !ids.isEmpty && ids.isSubset(of: checked) }, set: { if $0 { selected = checked.union(ids) } else { selected = checked.subtracting(ids) } }) }
    private func isExpanded(_ name: String) -> Bool { !search.isEmpty || !collapsed.contains(name) }
    private func chooseSkill() { let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false; if panel.runModal() == .OK, let url = panel.url { Task { await model.addLocal(url) } } }
}
