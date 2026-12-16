import SwiftUI
import SkillboxCore

/// This Mac, shown like any other row of Projekty: skills copied to the user's directories and one
/// document written to each client's user-level instructions file, so every session of a client sees
/// them whatever the project. It used to be a sheet behind `Więcej`.
struct MacInspector: View {
    let model: AppModel
    @State private var previews: [SkillSyncPreview] = []
    @State private var docPreviews: [GlobalDocPreview] = []
    @State private var hookPreviews: [HookPreview] = []
    @State private var drifted: [DriftedSkill] = []
    @State private var confirmingAdopt = false
    @State private var error = ""

    private var selection: AttachmentSelection { model.draftSelection(for: .global) }
    private var isDirty: Bool { model.isDirty(.global) }
    private var hasChanges: Bool { previews.contains { !$0.added.isEmpty || !$0.updated.isEmpty || !$0.removed.isEmpty } || docPreviews.contains(where: \.changed) || hookPreviews.contains(where: \.changed) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Space.row) {
                HStack(alignment: .firstTextBaseline) {
                    Label("Ten Mac", systemImage: "laptopcomputer").font(.title3.bold())
                    Spacer()
                }
                Text("Skille, dokument i hooki widoczne we wszystkich sesjach używanych klientów.").rowMetadata()
                if model.globalState != nil { ProjectStatusBadge(state: model.globalState) }
            }
            .padding(Space.page)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: Space.section) {
                    AttachmentPicker(skills: model.skills, servers: model.mcp.servers, docs: model.docs.docs, hooks: model.hookLibrary, selection: Binding(get: { selection }, set: { model.edit(.global, to: $0) }), forMac: true)
                    if !error.isEmpty { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).textSelection(.enabled) }
                    GroupBox("Podgląd") {
                        VStack(alignment: .leading, spacing: Space.row) {
                            if previews.isEmpty && docPreviews.isEmpty && hookPreviews.isEmpty { Text("Nic do synchronizacji.").rowMetadata() }
                            ForEach(previews, id: \.tool) { item in
                                VStack(alignment: .leading, spacing: Space.tight) {
                                    Text(item.target).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary).textSelection(.enabled)
                                    SyncChangeRows(added: item.added, updated: item.updated, removed: item.removed)
                                }
                            }
                            ForEach(drifted) { item in
                                Label("\(item.skillName) · \(item.tool.rawValue): zmiana w kopii, synchronizacja ją nadpisze", systemImage: "exclamationmark.triangle")
                                    .foregroundStyle(.orange).help(item.path)
                            }
                            if !drifted.isEmpty {
                                Button("Przejmij zmiany do biblioteki…") { confirmingAdopt = true }.disabled(model.isWorking)
                            }
                            ForEach(docPreviews, id: \.tool) { item in
                                VStack(alignment: .leading, spacing: Space.tight) {
                                    Text(item.file).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary).textSelection(.enabled)
                                    if item.changed {
                                        SyncChangeRows(added: item.added, updated: item.updated ? item.docID.map { [$0] } ?? [] : [], removed: item.removed)
                                    } else {
                                        Text("Dokument \(item.docID ?? "") bez zmian").rowMetadata()
                                    }
                                }
                            }
                            ForEach(hookPreviews, id: \.tool.rawValue) { item in
                                VStack(alignment: .leading, spacing: Space.tight) {
                                    Text(item.file).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary).textSelection(.enabled)
                                    if item.changed {
                                        SyncChangeRows(added: item.added, updated: item.updated, removed: item.removed)
                                        FileChangeDisclosure(file: item.file, content: item.content, emptyMeansRemoval: "W pliku zostałyby tylko hooki Agentboxa, więc zostanie usunięty.")
                                    } else {
                                        Text("Hooki bez zmian").rowMetadata()
                                    }
                                    ForEach(item.edited, id: \.self) { name in
                                        Label("Hook \(name) zmieniony w tym pliku, synchronizacja go nadpisze", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                                    }
                                }
                            }
                        }.padding(6).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(Space.page)
            }
            SheetFooter {
                Button("Zapisz") { Task { _ = await save() } }.disabled(!isDirty || model.isWorking)
                // A failed save must not go on to apply the selection that was there before.
                Button(isDirty ? "Zapisz i synchronizuj" : "Synchronizuj") {
                    Task { if await save() { if !(await model.syncGlobal()) { error = model.message }; await refresh() } }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!(isDirty || hasChanges) || model.isWorking)
            }
        }
        .confirmationDialog("Przejąć zmiany z Tego Maca do biblioteki?", isPresented: $confirmingAdopt) {
            Button("Przejmij zmiany", role: .destructive) {
                Task { if !(await model.adoptGlobalChanges(drifted)) { error = model.message }; await refresh() }
            }
            Button("Anuluj", role: .cancel) {}
        } message: { Text("Kopie w bibliotece zostaną zastąpione wersjami z katalogów użytkownika. Projekty z tymi skillami dostaną zmianę przy synchronizacji.") }
        .onChange(of: selection) { Task { await refresh() } }
        .onChange(of: model.generation) { Task { await refresh() } }
        .task { await refresh() }
    }

    private func save() async -> Bool {
        guard await model.saveDraft(.global, named: "Ten Mac") else { error = model.message; return false }
        return true
    }

    /// The preview follows the checkboxes, not the last saved choice.
    private func refresh() async {
        do {
            previews = try await model.previewGlobalSync(selection)
            docPreviews = try await model.previewGlobalDocs(selection)
            hookPreviews = try await model.previewGlobalHooks(selection)
            drifted = try await model.driftedGlobalSkills()
            error = ""
        } catch { previews = []; docPreviews = []; hookPreviews = []; drifted = []; self.error = error.localizedDescription }
    }
}
