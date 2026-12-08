import SwiftUI
import SkillboxCore

/// `agentbox git` in the window: skills and documents follow you to another Mac through a
/// repository. Projects, choices and `mcp.json` stay here — the allow-list decides that, not this card.
struct LibraryGitCard: View {
    let model: AppModel
    @State private var remote = ""
    @State private var commitMessage = ""
    @State private var confirmPull = false

    var body: some View {
        GroupBox("Git biblioteki") {
            VStack(alignment: .leading, spacing: Space.section - 2) {
                if let status = model.gitStatus, status.initialized {
                    Text("Gałąź \(status.branch ?? "—") · zdalne: \(status.remote ?? "brak") · niezapisane zmiany: \(status.changes) · do wypchnięcia: \(status.ahead.map(String.init) ?? "—")").rowMetadata().textSelection(.enabled)
                    HStack {
                        TextField("Opis zmian (opcjonalnie)", text: $commitMessage).textFieldStyle(.roundedBorder).frame(maxWidth: 260)
                        Button("Zapisz i wypchnij") { Task { if await model.pushGit(message: commitMessage) { commitMessage = "" } } }
                            .disabled(model.isWorking || status.remote == nil)
                        Button("Pobierz…") { confirmPull = true }.disabled(model.isWorking || status.remote == nil)
                    }
                } else if model.gitStatus != nil {
                    HStack {
                        TextField("Adres prywatnego repozytorium (opcjonalnie)", text: $remote).textFieldStyle(.roundedBorder).frame(maxWidth: 360)
                        Button("Włącz Git") { Task { await model.initGit(remote: remote.trimmingCharacters(in: .whitespaces)) } }.disabled(model.isWorking)
                    }
                }
                Text("Do repozytorium trafiają tylko skills/, catalog.json i docs.json. Projekty, wybory i mcp.json (tokeny) zostają na tym Macu.").rowMetadata()
            }
            .padding(Space.row).frame(maxWidth: .infinity, alignment: .leading)
        }
        .task { await model.loadGitStatus() }
        .confirmationDialog("Pobrać bibliotekę z repozytorium?", isPresented: $confirmPull) {
            Button("Pobierz") { Task { await model.pullGit() } }
            Button("Anuluj", role: .cancel) {}
        } message: { Text("Najpierw powstanie snapshot. Pobranie odmówi, gdy biblioteka ma niezapisane zmiany. Pliki w projektach zmieni dopiero synchronizacja.") }
    }
}
