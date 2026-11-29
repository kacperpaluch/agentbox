import Foundation

public enum AgentboxRootPreference {
    /// `nil` when no folder was chosen. A file that exists but cannot be read throws: falling back
    /// to the default folder would quietly open a different library than the one the user chose.
    public static func load(home: URL = FileManager.default.homeDirectoryForCurrentUser) throws -> URL? {
        let file = home.appending(path: ".config/agentbox/root")
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let text = try String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : URL(fileURLWithPath: text)
    }

    public static func save(_ root: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) throws {
        let file = home.appending(path: ".config/agentbox/root")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (root.standardizedFileURL.path + "\n").write(to: file, atomically: true, encoding: .utf8)
    }
}

extension AgentboxRootPreference {
    /// The window used to keep its own copy of the choice in its defaults, ahead of this file, so a
    /// folder picked in the terminal never reached it. The file is now the only record: a choice
    /// only the window had moves here once. When both exist and disagree the file wins, and the
    /// window's value is returned so the caller can say which folder it stopped using.
    public static func adoptLegacyChoice(_ legacy: String?, home: URL = FileManager.default.homeDirectoryForCurrentUser) throws -> String? {
        guard let legacy, !legacy.isEmpty else { return nil }
        let legacyURL = URL(fileURLWithPath: legacy).standardizedFileURL
        guard let shared = try load(home: home) else { try save(legacyURL, home: home); return nil }
        return shared.standardizedFileURL.path == legacyURL.path ? nil : legacyURL.path
    }
}

extension SkillboxService {
    /// Makes `url` the library the window and the CLI open. A library already there is attached
    /// after it reads cleanly; an empty folder gets a copy of the current library first. The choice
    /// is saved only after that worked, so a failure leaves the old library in charge.
    public static func switchLibrary(to url: URL, from current: SkillboxService?, home: URL = FileManager.default.homeDirectoryForCurrentUser) async throws -> (service: SkillboxService, attachedExisting: Bool) {
        let existing = isExistingLibrary(at: url)
        let candidate: SkillboxService
        if existing {
            candidate = try SkillboxService(root: url)
            try await candidate.validateLibrary()
        } else {
            // With the library unavailable there is nothing to copy; going on would open an empty
            // library and report it as the user's, copied.
            guard let current else { throw SkillboxError.commandFailed("Obecna biblioteka jest niedostępna, więc nie ma czego skopiować. Wskaż folder istniejącej biblioteki albo podłącz dysk, na którym leży.") }
            try await current.copyLibrary(to: url)
            candidate = try SkillboxService(root: url)
        }
        try AgentboxRootPreference.save(url, home: home)
        return (candidate, existing)
    }
}
