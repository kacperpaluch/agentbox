import Foundation

extension AgentboxCommand {
    /// Full backups of the library (`Ustawienia → Backup`). Restoring replaces the whole library, so
    /// it asks for `--yes` like every other command that overwrites what is there.
    static func backup(_ rest: [String], service: SkillboxService, args: [String]) async throws -> [String] {
        switch rest.first {
        case "list":
            let backups = try await service.fullBackups()
            guard !backups.isEmpty else { return ["Brak pełnych backupów."] }
            return backups.map { "\($0.name)\t\($0.label ?? "—")\t\($0.createdAt.formatted(date: .numeric, time: .shortened))\t\($0.applicationVersion)\($0.problem.map { "\t✗ \($0)" } ?? "")" }
        case "create":
            return ["Utworzono pełny backup: \(try await service.createFullBackup(applicationVersion: "CLI", label: option("--name", in: args)).name)"]
        case "restore" where rest.count >= 2:
            guard args.contains("--yes") else { return ["Przywrócenie \(rest[1]) zastąpi całą bibliotekę jego zawartością.", "Dodaj --yes, aby przywrócić."] }
            try await service.restoreFullBackup(named: rest[1])
            return ["Przywrócono pełny backup: \(rest[1])"]
        case "delete" where rest.count >= 2:
            try await service.deleteFullBackup(named: rest[1])
            return ["Usunięto pełny backup: \(rest[1])"]
        default: throw UsageError(help(under: ["backup"]))
        }
    }

    /// The recovery snapshots taken before every change to the library's metadata.
    static func snapshot(_ rest: [String], service: SkillboxService, args: [String]) async throws -> [String] {
        switch rest.first {
        case "list":
            let snapshots = try await service.librarySnapshots()
            guard !snapshots.isEmpty else { return ["Brak snapshotów biblioteki."] }
            return snapshots.map { "\($0.name)\t\($0.date.formatted(date: .numeric, time: .shortened))\t\($0.files.joined(separator: ", "))" }
        case "restore" where rest.count >= 2:
            guard args.contains("--yes") else { return ["Przywrócenie \(rest[1]) zastąpi pliki biblioteki ich wersją z tego snapshotu.", "Dodaj --yes, aby przywrócić."] }
            let files = try await service.restoreLibrarySnapshot(named: rest[1])
            return ["Przywrócono snapshot biblioteki: \(files.joined(separator: ", "))"]
        default: throw UsageError(help(under: ["snapshot"]))
        }
    }

    /// Which library the commands open, and switching it. The window reads the same file, so a
    /// folder chosen here is the one it opens next time — they used to keep separate records.
    static func library(_ rest: [String], service: SkillboxService, home: URL, environment: [String: String]) async throws -> [String] {
        let override = environment["SKILLBOX_HOME"]
        switch rest.first {
        case nil:
            let source = override != nil ? "SKILLBOX_HOME" : (try AgentboxRootPreference.load(home: home) != nil ? "~/.config/agentbox/root" : "folder domyślny")
            return ["\(service.store.root.path)\t\(source)"]
        case "move" where rest.count >= 2:
            // With the override set, the saved choice would be ignored by this very shell.
            guard override == nil else { throw SkillboxError.invalidInput("SKILLBOX_HOME jest ustawione, więc wybrany folder i tak nie zostałby użyty — usuń zmienną i spróbuj ponownie") }
            let url = URL(fileURLWithPath: rest[1]).standardizedFileURL
            let switched = try await SkillboxService.switchLibrary(to: url, from: service, home: home)
            return [(switched.attachedExisting ? "Podłączono istniejącą bibliotekę: " : "Skopiowano bibliotekę do ") + url.path,
                    "Otwarte okno Agentbox przełączy się po ponownym uruchomieniu."]
        default: throw UsageError(help(under: ["library"]))
        }
    }
}
