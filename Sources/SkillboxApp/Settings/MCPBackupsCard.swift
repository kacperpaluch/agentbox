import SwiftUI
import SkillboxCore

/// `agentbox mcp backups` and `mcp restore`: the previous version of each client MCP file a sync
/// replaced in a project, newest first.
struct MCPBackupsCard: View {
    let model: AppModel
    @State private var restoring: MCPBackup?

    var body: some View {
        GroupBox("Kopie plików MCP w projektach") {
            VStack(alignment: .leading, spacing: Space.tight) {
                if model.mcpBackups.isEmpty {
                    Text("Brak kopii. Powstają, gdy synchronizacja zmienia plik MCP w projekcie.").rowMetadata()
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(model.mcpBackups) { backup in
                                HStack {
                                    Text(backup.file).font(.system(.caption, design: .monospaced)).lineLimit(1).truncationMode(.head).textSelection(.enabled)
                                    Spacer()
                                    Text(backup.createdAt, format: .dateTime).rowMetadata()
                                    Button("Przywróć…") { restoring = backup }.controlSize(.small).disabled(model.isWorking)
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 180)
                }
                Text("Kopie mogą zawierać tokeny: pliki 0600, tylko na tym Macu.").rowMetadata()
            }
            .padding(Space.row).frame(maxWidth: .infinity, alignment: .leading)
        }
        .task { await model.loadMCPBackups() }
        .confirmationDialog("Przywrócić \(restoring?.file ?? "")?", presenting: $restoring) { backup in
            Button("Przywróć") { Task { await model.restoreMCPBackup(backup) } }
            Button("Anuluj", role: .cancel) {}
        } message: { _ in Text("Obecna wersja też trafi do kopii. Następna synchronizacja zatrzyma się na przywróconych wpisach; nadpiszesz je opcją nadpisania zmian w podglądzie.") }
    }
}
