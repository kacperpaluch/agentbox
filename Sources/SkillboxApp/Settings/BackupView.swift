import SwiftUI
import SkillboxCore

/// Local backup and recovery live together: full backups protect the whole library, while snapshots
/// provide short-term recovery of its metadata. One list answers "przywróć stan z…" — the user does
/// not have to know which mechanism made a given point in time.
struct BackupView: View {
    let model: AppModel
    var embedded = false
    @State private var fullBackupToRestore: FullBackupInfo?
    @State private var fullBackupToDelete: FullBackupInfo?
    @State private var snapshotToRestore: LibrarySnapshot?
    @State private var backupName = ""
    @State private var confirmEmptyTrash = false
    @AppStorage("AgentboxAutoBackup") private var autoBackup = true

    fileprivate struct Entry: Identifiable {
        fileprivate enum Kind { case snapshot(LibrarySnapshot), full(FullBackupInfo) }
        let kind: Kind
        var id: String { kind.id }
        var date: Date { kind.date }
        var label: String? { if case .full(let backup) = kind { backup.label } else { nil } }
        var detail: String { kind.detail }
        var problem: String? { kind.problem }
    }

    private var entries: [Entry] {
        (model.librarySnapshots.map { Entry(kind: .snapshot($0)) } + model.fullBackups.map { Entry(kind: .full($0)) })
            .sorted { $0.date > $1.date }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.page + 2) {
                if !embedded {
                    Label("Backup i odzyskiwanie", systemImage: "externaldrive.badge.timemachine").font(.largeTitle.bold())
                    Text("Pełne kopie lokalne chronią bibliotekę, projekty i wszystkie wartości MCP.").foregroundStyle(.secondary)
                }

                GroupBox("Automatyzacja") {
                    VStack(alignment: .leading, spacing: Space.section - 2) {
                        Toggle("Automatycznie twórz pełny backup lokalny raz dziennie", isOn: $autoBackup)
                        Text("Kopie są przechowywane lokalnie w folderze biblioteki. Zawierają także projekty oraz wartości MCP.").rowMetadata()
                        if let latest = model.fullBackups.first(where: { $0.problem == nil }) {
                            Text("Ostatni pełny backup: \(latest.createdAt, format: .relative(presentation: .named)) (\(latest.createdAt, format: .dateTime))").rowMetadata()
                        } else { Text("Ostatni pełny backup: jeszcze żaden.").rowMetadata() }
                        if let error = model.automaticBackupError { Label(error, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange).textSelection(.enabled) }
                    }.padding(Space.row).frame(maxWidth: .infinity, alignment: .leading)
                }

                LibraryTransferCard(model: model)

                trashCard

                MCPBackupsCard(model: model)

                VStack(alignment: .leading, spacing: Space.section - 2) {
                    HStack {
                        Label("Przywróć stan z…", systemImage: "clock.arrow.circlepath").font(.title2.bold())
                        Spacer()
                        TextField("Nazwa (opcjonalnie)", text: $backupName).textFieldStyle(.roundedBorder).frame(width: 160)
                        Button("Utwórz pełny backup") { Task { if await model.createFullBackup(named: backupName.trimmingCharacters(in: .whitespaces)) { backupName = "" } } }.buttonStyle(.borderedProminent)
                        Button("Odśwież") { Task { await model.loadFullBackups(); await model.loadRecovery() } }.buttonStyle(.bordered)
                    }
                    Text("Pełny backup zastępuje całą bibliotekę, projekty i wartości MCP. Snapshot przywraca metadane: katalog, wybory, MCP i dokumenty; katalog skills zostaje bez zmian. Pliki projektów odtwarza synchronizacja. Zostaje 14 ostatnich kopii automatycznych, 14 nazwanych i 10 snapshotów.").foregroundStyle(.secondary)
                    Label("Pliki są czytelne i niezaszyfrowane — nie udostępniaj folderu backups.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)

                    if entries.isEmpty {
                        Text("Brak kopii do przywrócenia.").rowMetadata()
                    } else {
                        VStack(spacing: Space.row) {
                            ForEach(entries) { entry in row(entry) }
                        }
                    }
                }
            }
            .frame(maxWidth: 760, alignment: .leading)
            .padding(Space.page + 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(embedded ? "Ustawienia" : "Backup")
        .task { await model.loadFullBackups(); await model.loadRecovery(); await model.loadTrash() }
        .confirmationDialog("Opróżnić kosz?", isPresented: $confirmEmptyTrash) {
            Button("Usuń na zawsze", role: .destructive) { Task { await model.emptyTrash() } }
            Button("Anuluj", role: .cancel) {}
        } message: { Text("\(PolishNoun.skill(model.trashedSkills.count)) zostanie usuniętych na zawsze. Tego nie cofnie żaden snapshot.") }
        .confirmationDialog("Przywrócić pełny backup?", presenting: $fullBackupToRestore) { backup in
            Button("Przywróć wszystkie dane", role: .destructive) { Task { await model.restoreFullBackup(backup) } }
            Button("Anuluj", role: .cancel) {}
        } message: { _ in
            Text("Aktualna biblioteka, projekty, skille, MCP i sekrety zostaną zastąpione. Agentbox najpierw zachowa pełną kopię aktualnego stanu w backups/restore-rollbacks.")
        }
        .confirmationDialog("Usunąć pełny backup?", presenting: $fullBackupToDelete) { backup in Button("Usuń backup", role: .destructive) { Task { await model.deleteFullBackup(backup) } }; Button("Anuluj", role: .cancel) {} } message: { _ in Text("Ta kopia zawierająca również sekrety zostanie trwale usunięta z lokalnego folderu backups/full.") }
        .confirmationDialog("Przywrócić snapshot biblioteki?", presenting: $snapshotToRestore) { snapshotToRestore in
            Button("Przywróć bibliotekę", role: .destructive) { Task { await model.restoreLibrary(snapshotToRestore) } }
            Button("Anuluj", role: .cancel) {}
        } message: { _ in Text("Obecny stan zostanie zachowany jako nowy snapshot. Wrócą metadane biblioteki, w tym mcp.json z wartościami MCP (np. tokenami) z tamtej chwili. Katalog skills zostaje bez zmian.") }
    }

    /// Deleted skills, restorable for `trashRetentionDays`. Kept apart from the list above: a
    /// restore here brings back one skill, not a point in time.
    private var trashCard: some View {
        GroupBox("Kosz") {
            VStack(alignment: .leading, spacing: Space.section - 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Usunięte skille są tu przez \(SkillboxService.trashRetentionDays) dni. Przywrócony skill wraca z nazwą, tagami i źródłem, bez przypisań do projektów.").rowMetadata()
                    Spacer()
                    if !model.trashedSkills.isEmpty {
                        Button("Opróżnij kosz…", role: .destructive) { confirmEmptyTrash = true }.buttonStyle(.bordered).disabled(model.isWorking)
                    }
                }
                if model.trashedSkills.isEmpty {
                    Text("Kosz jest pusty.").rowMetadata()
                } else {
                    ForEach(model.trashedSkills) { item in
                        HStack {
                            Image(systemName: item.problem == nil ? "text.book.closed" : "exclamationmark.triangle.fill")
                                .foregroundStyle(item.problem == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.skill.name).rowTitle()
                                if let problem = item.problem { Text(problem).font(.caption).foregroundStyle(.orange).textSelection(.enabled) }
                                else { Text("usunięty \(item.deletedAt, format: .relative(presentation: .named))").rowMetadata() }
                            }
                            Spacer()
                            Button("Przywróć") { Task { await model.restoreTrashed(item) } }.buttonStyle(.bordered)
                                .disabled(item.problem != nil || model.isWorking)
                        }
                    }
                }
            }.padding(Space.row).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private func row(_ entry: Entry) -> some View {
        HStack {
            Image(systemName: entry.problem == nil ? "archivebox.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(entry.problem == nil ? AnyShapeStyle(.tint) : AnyShapeStyle(.orange))
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: Space.row) {
                    if let label = entry.label { Text(label).rowTitle(); Text(entry.date, format: .relative(presentation: .named)).rowMetadata() }
                    else { Text(entry.date, format: .relative(presentation: .named)).rowTitle() }
                    Text(entry.date, format: .dateTime).rowMetadata()
                }
                Text(entry.detail).rowMetadata()
                if let problem = entry.problem {
                    Text("Uszkodzona — nie da się przywrócić: \(problem)").font(.caption).foregroundStyle(.orange).textSelection(.enabled)
                }
            }
            Spacer()
            if entry.problem == nil {
                Button("Przywróć") {
                    switch entry.kind {
                    case .snapshot(let snapshot): snapshotToRestore = snapshot
                    case .full(let backup): fullBackupToRestore = backup
                    }
                }.buttonStyle(.bordered)
            }
            if case .full(let backup) = entry.kind {
                Button("Usuń", role: .destructive) { fullBackupToDelete = backup }.buttonStyle(.bordered)
            }
        }
    }
}

fileprivate extension BackupView.Entry.Kind {
    var id: String {
        switch self {
        case .snapshot(let value): return "snapshot/\(value.name)"
        case .full(let value): return "full/\(value.name)"
        }
    }
    var date: Date {
        switch self {
        case .snapshot(let value): return value.date
        case .full(let value): return value.createdAt
        }
    }
    var detail: String {
        switch self {
        case .snapshot(let value): return value.name
        case .full(let value): return value.name
        }
    }
    var problem: String? {
        switch self {
        case .snapshot: return nil
        case .full(let value): return value.problem
        }
    }
}
