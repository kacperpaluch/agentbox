import SwiftUI
import SkillboxCore

/// The library of shared `AGENTS.md` texts.
struct DocsPane: View {
    let model: AppModel
    let search: String
    let selectedTag: String
    @State private var editingDoc: AgentDoc?
    @State private var creatingDoc = false
    @State private var docToDelete: AgentDoc?
    /// Read while the dialog is open, so the question says how far the deletion reaches.
    @State private var usageForDeletion: UsageReport?
    /// The list's own selection (click, ⌘, ⇧); Return or a double click opens a single document.
    @State private var selected = Set<String>()
    private var checked: Set<String> { selected.intersection(model.docs.docs.map(\.id)) }
    @State private var showBatchTags = false
    @State private var confirmBatchDelete = false
    private var existingTags: [String] { Array(Set(model.docs.docs.flatMap(\.tags))).sorted() }
    private var sortedDocs: [AgentDoc] {
        model.docs.docs
            .filter { libraryMatches(name: $0.name, id: $0.id, tags: $0.tags, content: $0.content, search: search, selectedTag: selectedTag) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        VStack(spacing: 0) {
            actionBar
            if model.docs.docs.isEmpty {
                ContentUnavailableView {
                    Label("Brak dokumentów", systemImage: "doc.text")
                } description: {
                    Text("Dodaj tekst, który ma trafić jako AGENTS.md do wybranych projektów. CLAUDE.md w tych projektach powstanie automatycznie.")
                } actions: {
                    Button("Dodaj dokument…") { creatingDoc = true }.buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if sortedDocs.isEmpty {
                ContentUnavailableView("Nic nie pasuje", systemImage: "magnifyingglass", description: Text("Zmień wyszukiwanie albo wybrany tag."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(selection: $selected) {
                    ForEach(sortedDocs) { doc in
                        DocRow(doc: doc, matchedInContent: !search.isEmpty && !libraryNameMatches(name: doc.name, id: doc.id, tags: doc.tags, search: search), usageKey: AnyHashable([AnyHashable(doc.id), AnyHashable(doc.tags), AnyHashable(model.selections)]), usage: { await model.usage(ofDoc: doc.id) }, onEdit: { editingDoc = doc }, onDelete: { docToDelete = doc })
                            .tag(doc.id)
                    }
                }
                .contextMenu(forSelectionType: String.self) { ids in
                    if let doc = doc(in: ids) {
                        Button("Edytuj…") { editingDoc = doc }
                        Divider()
                        Button("Usuń…", role: .destructive) { docToDelete = doc }
                    } else if ids.count > 1 {
                        Button("Dodaj tagi (\(ids.count))…") { selected = ids; showBatchTags = true }
                        Divider()
                        Button("Usuń zaznaczone (\(ids.count))…", role: .destructive) { selected = ids; confirmBatchDelete = true }
                    }
                } primaryAction: { ids in editingDoc = doc(in: ids) }
                .onDeleteCommand { if let doc = doc(in: checked) { docToDelete = doc } else if !checked.isEmpty { confirmBatchDelete = true } }
            }
        }
        .sheet(isPresented: $creatingDoc) { NewDocView(existingTags: existingTags, existingIDs: Set(model.docs.docs.map(\.id))) { draft in await model.createDoc(id: draft.id, name: draft.name, tags: draft.tags, content: draft.content) } }
        .sheet(item: $editingDoc) { doc in DocEditorView(model: model, doc: doc, existingTags: existingTags) }
        .sheet(isPresented: $showBatchTags) { BatchTagView(count: checked.count, existingTags: existingTags, noun: .document) { text in await model.addDocTags(checked, text: text) } }
        .confirmationDialog("Usunąć dokument \(docToDelete?.name ?? "")?", presenting: $docToDelete) { docToDelete in
            Button("Usuń", role: .destructive) { Task { await model.deleteDoc(docToDelete.id) } }
            Button("Anuluj", role: .cancel) {}
        } message: { _ in Text("\((usageForDeletion?.summary).map { "Używany przez: \($0). " } ?? "")Dokument zniknie z biblioteki i z przypisań. Jego AGENTS.md i import w CLAUDE.md znikną z projektów przy kolejnej synchronizacji.") }
        .confirmationDialog("Usunąć \(PolishNoun.document(checked.count))?", isPresented: $confirmBatchDelete) {
            Button("Usuń \(PolishNoun.document(checked.count))", role: .destructive) { let ids = checked; selected.removeAll(); Task { await model.deleteDocs(ids) } }
            Button("Anuluj", role: .cancel) {}
        } message: { Text("Dokumenty znikną z biblioteki i z przypisań. Ich AGENTS.md znikną z projektów przy kolejnej synchronizacji.") }
        .task(id: docToDelete?.id) { usageForDeletion = docToDelete == nil ? nil : await model.usage(ofDoc: docToDelete!.id) }
    }

    private var actionBar: some View {
        ActionBar {
            if checked.count < 2 {
                Button { creatingDoc = true } label: { Label("Dodaj dokument", systemImage: "plus") }.buttonStyle(.borderedProminent)
            } else {
                Text("Wybrano \(checked.count)").rowMetadata()
                Button { showBatchTags = true } label: { Label("Dodaj tagi", systemImage: "tag") }.buttonStyle(.borderedProminent)
                Button(role: .destructive) { confirmBatchDelete = true } label: { Label("Usuń", systemImage: "trash") }.buttonStyle(.bordered).disabled(model.isWorking)
                Button("Odznacz") { selected.removeAll() }.buttonStyle(.bordered)
            }
            Spacer()
            Text(sortedDocs.count == model.docs.docs.count ? PolishNoun.document(model.docs.docs.count) : "\(sortedDocs.count) z \(model.docs.docs.count)").rowMetadata()
        }
    }

    private func doc(in ids: Set<String>) -> AgentDoc? { ids.count == 1 ? model.docs.docs.first { ids.contains($0.id) } : nil }
}
