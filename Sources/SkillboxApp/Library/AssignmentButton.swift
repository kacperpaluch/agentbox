import SwiftUI
import SkillboxCore

struct AssignmentButton: View {
    let model: AppModel
    let item: LibraryItemReference
    let name: String
    var detailed = false
    @State private var editing = false

    var body: some View {
        let targets = model.assignments(item)
        let names = model.projects.filter { targets.contains(.project($0.id)) }.map(\.name)
        let global = targets.contains(.global)
        let label = names.isEmpty ? (global ? "Globalnie" : "Przypisz…")
            : (global ? "Globalnie + " : "") + (names.count == 1 ? names[0] : PolishNoun.project(names.count))
        Button { editing = true } label: {
            HStack(spacing: 4) {
                if global { Image(systemName: "globe") }
                Text(detailed ? model.impact(item, targets: targets) : label).lineLimit(detailed ? 2 : 1)
                if detailed { Image(systemName: "pencil") }
            }
        }
        .buttonStyle(.borderless).foregroundStyle(.tint)
        .accessibilityLabel("Przypisania: \(name), \(label)")
        .help((["Edytuj przypisania"] + (global ? ["Ten Mac"] : []) + names).joined(separator: "\n"))
        .sheet(isPresented: $editing) {
            AssignmentEditor(model: model, item: item, name: name, start: targets)
        }
    }
}

private struct AssignmentEditor: View {
    @Environment(\.dismiss) private var dismiss
    let model: AppModel
    let item: LibraryItemReference
    let name: String
    @State private var start: Set<SelectionTarget>
    @State private var chosen: Set<SelectionTarget>
    @State private var search = ""
    @State private var confirming = false
    @State private var failed = false

    init(model: AppModel, item: LibraryItemReference, name: String, start: Set<SelectionTarget>) {
        self.model = model; self.item = item; self.name = name
        _start = State(initialValue: start)
        _chosen = State(initialValue: start)
    }

    private func replacement(_ target: SelectionTarget) -> String? {
        guard case .document(let id) = item, let old = model.selection(for: target).docIDs.first, old != id else { return nil }
        return model.docs.docs.first { $0.id == old }?.name ?? old
    }

    private func row(_ target: SelectionTarget, _ title: String, path: String? = nil) -> some View {
        Toggle(isOn: Binding(get: { chosen.contains(target) }, set: { on in
            if on { chosen.insert(target) } else { chosen.remove(target) }
        })) {
            VStack(alignment: .leading) {
                Text(title)
                if let path { Text(path).rowMetadata().lineLimit(1).truncationMode(.middle) }
                if let old = replacement(target) { Text("Zastąpi dokument „\(old)”").font(.caption).foregroundStyle(.orange) }
            }
        }.toggleStyle(.checkbox)
    }

    var body: some View {
        let removed = start.subtracting(chosen)
        let added = chosen.subtracting(start)
        let replaced = added.filter { replacement($0) != nil }
        let affected = removed.union(replaced)
        let stale = model.assignments(item) != start
        let dirty = added.union(removed).contains { model.isDirty($0) }
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Przypisania · \(name)").font(.title2.bold()).lineLimit(2)
                if item.allowsGlobal { row(.global, "Ten Mac — globalnie") }
                TextField("Szukaj projektu", text: $search)
            }.padding(Space.page)
            List(model.projects.filter { search.isEmpty || $0.name.localizedStandardContains(search) || $0.path.localizedStandardContains(search) }) { project in
                row(.project(project.id), project.name, path: project.path).padding(.vertical, 2)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(model.impact(item, targets: chosen))
                Text("Zapis zmieni wybór. Pliki zmienią się po synchronizacji.").foregroundStyle(.secondary)
                if stale { Text("Przypisania zmieniły się. Otwórz okno ponownie.").foregroundStyle(.red) }
                if dirty { Text("Najpierw zapisz lub odrzuć zmiany w edytowanych miejscach.").foregroundStyle(.red) }
                if failed { Text(model.message).foregroundStyle(.red).textSelection(.enabled) }
            }.font(.callout).frame(maxWidth: .infinity, alignment: .leading).padding(Space.page)
            SheetFooter {
                Button("Anuluj") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Zapisz") {
                    if affected.isEmpty { save() } else { confirming = true }
                }.keyboardShortcut(.defaultAction).disabled(stale || dirty || start == chosen || model.isWorking)
            }
        }
        .sheetFrame(width: 520, height: 580)
        .confirmationDialog("Usunąć lub zastąpić dotychczasowe przypisania?", isPresented: $confirming) {
            Button("Zapisz zmiany", role: .destructive) { save(replace: !replaced.isEmpty) }
            Button("Anuluj", role: .cancel) {}
        } message: {
            Text(((affected.contains(.global) ? ["Ten Mac"] : []) + model.projects.filter { affected.contains(.project($0.id)) }.map(\.name)).joined(separator: "\n"))
        }
    }

    private func save(replace: Bool = false) {
        Task {
            if await model.saveAssignments(item, from: start, to: chosen, replace: replace) { dismiss() }
            else { failed = true }
        }
    }
}
