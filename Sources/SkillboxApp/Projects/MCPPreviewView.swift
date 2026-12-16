import SwiftUI
import SkillboxCore

struct MCPPreviewView: View {
    @Environment(\.dismiss) private var dismiss
    let model: AppModel; let project: Project
    @State private var preview: ProjectSyncPreview?; @State private var error = ""
    /// The explicit answer to the list of work the synchronization would overwrite.
    @State private var overwriting = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Synchronizacja · \(project.name)").font(.title2.bold())
            Text("Pełny plan zmian. Jeśli którykolwiek zapis się nie powiedzie, całość zostanie wycofana.").font(.caption).foregroundStyle(.secondary)
            Label("Pliki projektu mogą zawierać jawne, niezaszyfrowane sekrety. Agentbox dopisuje je do .git/info/exclude i nie zapisuje wartości lokalnych do pliku już śledzonego przez Git.", systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
            if preview?.mcp.contains(where: { $0.file.hasSuffix(".jsonc") }) == true { Label("W pliku OpenCode JSONC podmieniany jest wyłącznie zarządzany klucz `mcp`. Komentarze i pozostałe klucze zostają bez zmian.", systemImage: "text.badge.checkmark").font(.caption).foregroundStyle(.secondary) }
            if !error.isEmpty { Text(error).foregroundStyle(.red) }
            else if preview == nil { ProgressView() }
            else if let preview {
                if !preview.edits.isEmpty {
                    GroupBox {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("Zmienione w projekcie od ostatniej synchronizacji", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.callout.weight(.medium))
                            ForEach(preview.edits, id: \.self) { Text($0).font(.caption).textSelection(.enabled) }
                            Text("Skille zachowasz przez Przejmij z projektu…, a zmianę MCP lub hooka przenieś do biblioteki.").font(.caption).foregroundStyle(.secondary)
                            Toggle("Nadpisz te zmiany wersją z biblioteki", isOn: $overwriting).toggleStyle(.checkbox)
                        }.padding(6).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                ScrollView { VStack(alignment: .leading, spacing: 12) {
                Text("Skille").font(.headline)
                ForEach(preview.skills, id: \.target) { item in GroupBox { VStack(alignment: .leading, spacing: 6) { Text(item.target).font(.caption).foregroundStyle(.secondary); SyncChangeRows(added: item.added, updated: item.updated, removed: item.removed) }.padding(7) } label: { Label(item.tools.map(\.rawValue.capitalized).joined(separator: ", "), systemImage: "folder") } }
                Text("MCP").font(.headline).padding(.top, 4)
                ForEach(preview.mcp, id: \.tool.rawValue) { item in
                    GroupBox {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(item.file).font(.caption).foregroundStyle(.secondary)
                            SyncChangeRows(added: item.added, updated: item.edited, removed: item.removed)
                            FileChangeDisclosure(file: item.file, content: item.content, emptyMeansRemoval: "Plik nie jest potrzebny — nie zostanie utworzony, a istniejący pusty szkielet zostanie usunięty.")
                        }
                        .padding(7)
                    } label: { Label(item.tool.rawValue.capitalized, systemImage: "doc.text") }
                }
                if !preview.docs.isEmpty {
                    Text("Dokumenty").font(.headline).padding(.top, 4)
                    ForEach(preview.docs, id: \.file) { item in
                        GroupBox {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(item.file).font(.caption).foregroundStyle(.secondary)
                                SyncChangeRows(added: item.added, updated: [], removed: item.removed)
                                FileChangeDisclosure(file: item.file, content: item.content, leaveAsIs: item.leaveAsIs, emptyMeansRemoval: "Plik nie jest potrzebny — nie zostanie utworzony, a istniejący zarządzany plik zostanie usunięty.")
                            }
                            .padding(7)
                        } label: { Label(URL(fileURLWithPath: item.file).lastPathComponent, systemImage: "doc.text") }
                    }
                }
                if !preview.hooks.isEmpty {
                    Text("Hooki").font(.headline).padding(.top, 4)
                    ForEach(preview.hooks, id: \.tool.rawValue) { item in
                        GroupBox {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(item.file).font(.caption).foregroundStyle(.secondary)
                                SyncChangeRows(added: item.added, updated: item.updated, removed: item.removed)
                                FileChangeDisclosure(file: item.file, content: item.content, emptyMeansRemoval: "Plik nie jest potrzebny — w pliku zostałyby tylko hooki Agentboxa, więc zostanie usunięty.")
                            }
                            .padding(7)
                        } label: { Label(item.tool == .claude ? "Claude Code" : "Codex", systemImage: "bolt") }
                    }
                }
                if !preview.plugins.isEmpty {
                    Text("Pluginy Claude").font(.headline).padding(.top, 4)
                    ForEach(preview.plugins) { item in ClaudePluginPreviewRow(item: item) }
                }
            } } }
            HStack { Spacer(); Button("Zamknij") { dismiss() }; Button("Synchronizuj") { Task { if await model.syncEverything(project, overwritingEdits: overwriting) { dismiss() } } }.buttonStyle(.borderedProminent).disabled(!error.isEmpty || preview.map { !$0.edits.isEmpty && !overwriting } ?? true || model.isWorking) }
        }.padding(24).sheetFrame(width: 820, height: 700)
        // Okno arkusza zasłania overlay z App.swift, więc postęp musi być rysowany też tutaj.
        .overlay { if model.isWorking { WorkingOverlay(progress: model.progress) } }
        .task { do { preview = try await model.previewProjectSync(project) } catch { self.error = error.localizedDescription; model.reportError(error) } }
    }
}
