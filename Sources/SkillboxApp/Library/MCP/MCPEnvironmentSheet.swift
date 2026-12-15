import SwiftUI
import SkillboxCore

struct MCPEnvironmentSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: AppModel
    let server: MCPServer
    let field: MCPManagedField
    let onSuccess: () -> Void
    @State private var variable = ""
    @State private var shellNames: Set<String>?
    @State private var checkFailed = false
    @State private var failed = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Przenieś do zmiennej środowiskowej").font(.title2.bold())
                    Text("\(server.name) · \(field.key)").textSelection(.enabled)
                    Text("Obecnie · " + model.impact(.server(server.id))).rowMetadata()
                    if model.enabledTools.contains(.vibe) && SkillboxService.losesVibeSupport(server, moving: field) {
                        Label("Po tej zmianie synchronizacja pominie serwer w Vibe i usunie jego zarządzane wpisy w tym kliencie.", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                    TextField("Nazwa zmiennej", text: $variable)
                    if let shellNames {
                        if shellNames.contains(variable) {
                            Label("Powłoka już widzi tę nazwę. Sprawdź, czy wskazuje właściwą wartość.", systemImage: "exclamationmark.triangle")
                        } else {
                            Label("Zmienna nie jest dostępna w powłoce logowania.", systemImage: "exclamationmark.triangle")
                        }
                    } else if checkFailed {
                        Text("Nie udało się sprawdzić zmiennych powłoki.").foregroundStyle(.red)
                    } else { ProgressView().controlSize(.small) }
                    Text("Agentbox zapisze wartość w ~/.config/agentbox/mcp.env (0600) i zastąpi ją w bibliotece odwołaniem do zmiennej. Kopie w projektach pozostaną do synchronizacji.")
                    Text("Przed synchronizacją udostępnij zmienną klientom. Dla powłoki zsh dodaj do ~/.zshenv poniższy wiersz. Aplikacje otwierane z Findera mogą wymagać osobnej konfiguracji.")
                    Text(SkillboxService.mcpEnvironmentLoadLine(home: model.userHome)).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    if failed { Text(model.message).foregroundStyle(.red).textSelection(.enabled) }
                }.padding(Space.page)
            }
            SheetFooter {
                Button("Anuluj") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Przenieś") {
                    Task {
                        if await model.moveMCPValue(server, key: field.key, variable: variable) {
                            dismiss()
                            onSuccess()
                        } else { failed = true }
                    }
                }.buttonStyle(.borderedProminent).disabled(variable.isEmpty || model.isWorking || (shellNames == nil && !checkFailed))
            }
        }
        .sheetFrame(width: 540, height: 465)
        .task {
            variable = SkillboxService.environmentName(field.location == .header ? "\(server.name)_\(field.key)" : field.key)
            do { shellNames = try await Task.detached { Set(try SkillboxService.loginShellEnvironment().keys) }.value }
            catch { checkFailed = true }
        }
    }
}
