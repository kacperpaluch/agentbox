import SwiftUI

struct AppModelKey: FocusedValueKey { typealias Value = AppModel }
extension FocusedValues {
    var appModel: AppModel? {
        get { self[AppModelKey.self] }
        set { self[AppModelKey.self] = newValue }
    }
}

/// The menu bar's `Narzędzia`: the actions that used to hide under an unlabelled `⋯` in the
/// toolbar, with shortcuts. Only ⌘ and ⇧ — Option with a letter types Polish characters.
struct ToolsCommands: Commands {
    @FocusedValue(\.appModel) private var model

    var body: some Commands {
        CommandMenu("Narzędzia") {
            Button("Biblioteka") { model?.section = .library }.keyboardShortcut("1")
            Button("Projekty") { model?.section = .projects }.keyboardShortcut("2")
            Button("Ustawienia") { model?.section = .settings }.keyboardShortcut("3")
            Divider()
            Button("Sprawdź aktualizacje skilli") {
                model?.section = .library
                Task { await model?.checkUpdates() }
            }
            .keyboardShortcut("u")
            .disabled(isBusy)
            Button("Sprawdź stan projektów") {
                model?.section = .projects
                Task { await model?.refreshProjects() }
            }
            .keyboardShortcut("r")
            .disabled(isBusy)
            Button("Synchronizuj wszystkie projekty…") {
                model?.section = .projects
                model?.requestsSyncAll = true
            }
            .keyboardShortcut("s", modifiers: [.command, .shift])
            .disabled(isBusy)
            Button("Odśwież bibliotekę i zsynchronizuj projekty…") { Task { await model?.refresh() } }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(isBusy)
            Divider()
            Button("Historia operacji") { model?.showsHistory = true }
                .keyboardShortcut("y")
                .disabled(model == nil)
        }
    }

    private var isBusy: Bool { model?.isWorking ?? true }
}
