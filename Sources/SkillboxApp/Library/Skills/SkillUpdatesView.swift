import SwiftUI
import SkillboxCore

struct SkillUpdatesView: View {
    @Environment(\.dismiss) private var dismiss
    let model: AppModel
    let plan: SkillUpdatePlan
    let synchronizing: Bool
    @State private var selected = Set<String>()
    @State private var error = ""
    /// New repository skills added from this sheet, so their button says so.
    @State private var added = Set<String>()
    @State private var removingUpstream = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Aktualizacje skilli").font(.title2.bold())
            Text("Wybierz aktualizacje do przyjęcia. Przed zapisem powstanie pełny backup biblioteki.").font(.caption).foregroundStyle(.secondary)
            if synchronizing { Label("Po przyjęciu wyboru Agentbox zsynchronizuje projekty. Odznaczone aktualizacje pozostaną na później.", systemImage: "arrow.triangle.2.circlepath").font(.caption) }
            Label("Pliki skilli mogą zawierać prywatne dane i kod. Podgląd pokazuje ich jawną treść.", systemImage: "eye").font(.caption).foregroundStyle(.secondary)
            if !error.isEmpty { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(plan.failed, id: \.id) { failure in
                        HStack(alignment: .firstTextBaseline) {
                            Text("Nie udało się sprawdzić \(failure.id): \(failure.reason)").foregroundStyle(.red).font(.caption).textSelection(.enabled)
                            Spacer()
                            // The library's own edits clash with the source: taking the source's version is the other way out.
                            if plan.overwritable.contains(failure.id) {
                                Button("Zastąp wersją ze źródła…") { Task { await model.prepareUpdateReview(ids: [failure.id], synchronizing: synchronizing, overwrite: true) } }
                                    .controlSize(.small).disabled(model.isWorking)
                            }
                        }
                    }
                    if plan.updates.isEmpty { Text("Brak zmian do przyjęcia\(plan.failed.isEmpty ? " — skille są aktualne." : " w poprawnie sprawdzonych skillach.")") }
                    ForEach(plan.updates) { update in
                        GroupBox {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Toggle(update.skill.name, isOn: Binding(get: { selected.contains(update.id) }, set: { if $0 { selected.insert(update.id) } else { selected.remove(update.id) } })).toggleStyle(.checkbox).font(.headline)
                                    if update.mergedLocalChanges { MetaBadge(text: "Twoje zmiany zachowane", tint: .accentColor).help("Kopia w bibliotece miała własne zmiany; nowa wersja to zmiany ze źródła scalone z nimi.") }
                                    if update.isBlocked { MetaBadge(text: "Audyt: krytyczne", tint: .red) }
                                }
                                Text("Rewizja: \(update.skill.source.revision.map { String($0.prefix(12)) } ?? "lokalna") → \(update.revision.map { String($0.prefix(12)) } ?? "lokalna")").font(.caption).foregroundStyle(.secondary)
                                Text(update.usage.projects.isEmpty ? "Brak przypisanych projektów" : "Projekty: " + update.usage.projects.joined(separator: ", ")).font(.caption)
                                if update.usage.global { Text("Używany także globalnie na tym Macu").font(.caption) }
                                ForEach(Array(update.findings.enumerated()), id: \.offset) { _, finding in
                                    Label("\(finding.file):\(finding.line) — \(finding.rule)\n\(finding.excerpt)", systemImage: finding.severity == .critical ? "xmark.octagon" : "exclamationmark.triangle")
                                        .font(.caption).foregroundStyle(finding.severity == .critical ? .red : .orange).textSelection(.enabled)
                                }
                                SkillChangesView(changes: update.changes)
                            }.padding(6).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    if !plan.newUpstream.isEmpty {
                        GroupBox("Nowe w repozytoriach") {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(plan.newUpstream) { item in
                                    HStack {
                                        Text(item.name).font(.callout.weight(.medium))
                                        Text("\(item.repository) · \(item.path)").rowMetadata().lineLimit(1)
                                        Spacer()
                                        Button(added.contains(item.id) ? "Dodano" : "Dodaj") { Task { if await model.addUpstream(item) { added.insert(item.id) } } }
                                            .controlSize(.small).disabled(added.contains(item.id) || model.isWorking)
                                    }
                                }
                                Text("Przyjęcie aktualizacji zapamiętuje te skille jako widziane — nie pojawią się tu ponownie.").rowMetadata()
                            }.padding(6).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    if !plan.removedUpstream.isEmpty {
                        GroupBox("Usunięte w repozytoriach") {
                            HStack(alignment: .firstTextBaseline) {
                                Text("Repozytorium nie ma już folderów tych skilli: \(plan.removedUpstream.joined(separator: ", ")). Kopie w bibliotece działają dalej, ale nie dostaną aktualizacji.").font(.caption)
                                Spacer()
                                Button("Usuń z biblioteki…") { removingUpstream = true }.controlSize(.small).disabled(model.isWorking)
                            }.padding(6)
                        }
                    }
                    if !plan.unchanged.isEmpty { Text("Bez zmian: \(plan.unchanged.joined(separator: ", "))").font(.caption).foregroundStyle(.secondary) }
                }
            }
            HStack {
                Button("Sprawdź ponownie") { Task { await model.prepareUpdateReview(synchronizing: synchronizing) } }.disabled(model.isWorking)
                Spacer()
                Button("Anuluj") { dismiss() }.disabled(model.isWorking)
                Button(synchronizing ? "Przyjmij wybór i synchronizuj" : "Przyjmij wybrane (\(selected.count))") {
                    Task {
                        if await model.acceptSkillUpdates(plan, selected: selected, synchronizing: synchronizing) { dismiss() }
                        else { error = model.message }
                    }
                }.buttonStyle(.borderedProminent).disabled(model.isWorking || (selected.isEmpty && !synchronizing && plan.newUpstream.isEmpty))
            }
        }
        .padding(24).sheetFrame(width: 860, height: 700)
        // A version the audit flags critically waits for a tick of its own.
        .onAppear { selected = Set(plan.updates.filter { !$0.isBlocked }.map(\.id)) }
        .interactiveDismissDisabled(model.isWorking)
        .overlay { if model.isWorking { WorkingOverlay(progress: model.progress) } }
        .confirmationDialog("Usunąć z biblioteki \(PolishNoun.skill(plan.removedUpstream.count))?", isPresented: $removingUpstream) {
            Button("Usuń", role: .destructive) { Task { await model.deleteSkills(Set(plan.removedUpstream)); dismiss() } }
            Button("Anuluj", role: .cancel) {}
        } message: { Text("\(plan.removedUpstream.joined(separator: ", ")) — skille trafią do kosza na 7 dni i znikną z projektów przy kolejnej synchronizacji.") }
    }
}
