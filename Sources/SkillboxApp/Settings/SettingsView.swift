import SwiftUI
import Sparkle
import SkillboxCore

struct SettingsView: View {
    let model: AppModel
    let updater: SPUUpdater
    @State private var section: SettingsSection = .general
    @State private var disabling: Tool?
    @State private var cleaning = false

    private enum SettingsSection: String, CaseIterable, Identifiable {
        case general = "Ogólne"
        case recovery = "Backup i odzyskiwanie"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Sekcja ustawień", selection: $section) {
                ForEach(SettingsSection.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 380)
            .padding(Space.page)
            Divider()

            switch section {
            case .general: generalSettings
            case .recovery: BackupView(model: model, embedded: true)
            }
        }
        .navigationTitle("Ustawienia")
        .confirmationDialog("Wyłączyć \(disabling?.rawValue.capitalized ?? "")?", presenting: $disabling) { tool in
            Button("Wyłącz i usuń jego pliki z projektów", role: .destructive) { disable(tool, cleaning: true) }
            Button("Tylko wyłącz") { disable(tool, cleaning: false) }
            Button("Anuluj", role: .cancel) {}
        } message: { _ in Text(Self.cleaningScope + " Pozostawione pliki nie będą już aktualizowane, także tokeny w konfiguracji MCP.") }
        .confirmationDialog("Usunąć pliki wyłączonych narzędzi z projektów?", isPresented: $cleaning) {
            Button("Usuń pliki", role: .destructive) { Task { await model.cleanDisabledTools() } }
            Button("Anuluj", role: .cancel) {}
        } message: { Text(Self.cleaningScope) }
    }

    private static let cleaningScope = "Usuwane są tylko skille i wpisy MCP zapisane przez Agentbox. Folder wspólny z włączonym narzędziem i skille zmienione w projekcie zostają, tak samo katalogi użytkownika."
    private func disable(_ tool: Tool, cleaning: Bool) {
        Task { await model.setEnabledTools(model.enabledTools.filter { $0 != tool }, cleaning: cleaning) }
    }

    private var generalSettings: some View {
        // The title above and the section picker already say where this is; a third heading only pushed
        // the settings down. A fixed reading width keeps descriptions from running 200 characters wide.
        ScrollView { VStack(alignment: .leading, spacing: 20) {
            UpdateSettingsCard(updater: updater)
            CLISettingsCard()
            GroupBox("Używane narzędzia") { VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 16) { ForEach(Tool.allCases, id: \.self) { tool in
                    let isOn = model.enabledTools.contains(tool)
                    Toggle(tool.rawValue.capitalized, isOn: Binding(get: { isOn }, set: { on in
                        if on { Task { await model.setEnabledTools(model.enabledTools + [tool]) } } else { disabling = tool }
                    }))
                    .toggleStyle(.checkbox)
                    // At least one client has to stay on, or no synchronization would do anything.
                    .disabled(model.isWorking || (isOn && model.enabledTools.count == 1))
                } }
                Text("Synchronizacja pomija wyłączone narzędzia i nie rusza ich plików.").font(.caption).foregroundStyle(.secondary)
                if model.enabledTools.count < Tool.allCases.count {
                    Button("Usuń pliki wyłączonych narzędzi z projektów…") { cleaning = true }.disabled(model.isWorking)
                }
            }.padding(8).frame(maxWidth: .infinity, alignment: .leading) }
            LibraryGitCard(model: model)
            GroupBox("Folder biblioteki") { VStack(alignment: .leading, spacing: 12) {
                Text(model.rootPath).font(.system(.body, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                HStack(alignment: .firstTextBaseline, spacing: Space.section) {
                    Button("Wybierz nowy folder…") { chooseFolder() }
                        .help("Istniejąca biblioteka zostanie podłączona bez kopiowania; do pustego folderu obecna zostanie skopiowana.")
                    Text("Skille, konfiguracja projektów i lokalne kopie zapasowe.").font(.caption).foregroundStyle(.secondary)
                }
            }.padding(8) }
            Spacer()
        }.frame(maxWidth: 760, alignment: .leading).padding(28).frame(maxWidth: .infinity, alignment: .leading) }
    }
    private func chooseFolder() { let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.canCreateDirectories = true; panel.prompt = "Wybierz"; if panel.runModal() == .OK, let url = panel.url { Task { await model.moveLibrary(to: url) } } }
}
