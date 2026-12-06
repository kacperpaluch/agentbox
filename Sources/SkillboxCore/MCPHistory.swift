import CryptoKit
import Foundation

/// A copy of a client's MCP file as it was right before Agentbox changed it.
public struct MCPBackup: Codable, Hashable, Sendable, Identifiable {
    /// `<file key>/<stamp>`; what `mcp restore` takes.
    public var id: String
    public var file: String
    public var createdAt: Date
}

/// Kept in `<library>/backups/mcp`, outside the projects: the project folders hold no history
/// (`AGENTS.md`), and `backups/` is already private (0700) and ignored by the library watcher.
/// The copies can hold tokens, so each is 0600 like `mcp.json`.
enum MCPHistory {
    static let keep = 20

    static func directory(library: URL) -> URL { library.appending(path: "backups/mcp") }

    static func key(for file: URL) -> String {
        SHA256.hash(data: Data(file.standardizedFileURL.path.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// Saves `previous` — the content `file` had — and drops the oldest copies beyond `keep`.
    static func record(previous: URL, of file: URL, in history: URL) throws {
        let fm = FileManager.default
        let folder = history.appending(path: key(for: file))
        for dir in [history.deletingLastPathComponent(), history, folder] where !fm.fileExists(atPath: dir.path) {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        try Data(file.standardizedFileURL.path.utf8).write(to: folder.appending(path: "source.txt"), options: .atomic)
        let stamp = ISO8601DateFormatter().string(from: .now).replacingOccurrences(of: ":", with: "-") + "-" + UUID().uuidString.prefix(4)
        let copy = folder.appending(path: stamp)
        try fm.copyItem(at: previous, to: copy)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: copy.path)
        let copies = try fm.contentsOfDirectory(atPath: folder.path).filter { $0 != "source.txt" }.sorted()
        for old in copies.dropLast(keep) { try fm.removeItem(at: folder.appending(path: old)) }
    }

    static func list(history: URL) throws -> [MCPBackup] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: history.path) else { return [] }
        var result: [MCPBackup] = []
        for folder in try fm.contentsOfDirectory(at: history, includingPropertiesForKeys: nil) where folder.hasDirectoryPath {
            let source = try String(contentsOf: folder.appending(path: "source.txt"), encoding: .utf8)
            for copy in try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey]) where copy.lastPathComponent != "source.txt" {
                let created = try copy.resourceValues(forKeys: [.creationDateKey]).creationDate ?? .distantPast
                result.append(MCPBackup(id: "\(folder.lastPathComponent)/\(copy.lastPathComponent)", file: source, createdAt: created))
            }
        }
        return result.sorted { $0.createdAt > $1.createdAt }
    }
}

extension SkillboxService {
    var mcpHistoryDirectory: URL { MCPHistory.directory(library: store.root) }

    /// Copies of MCP files Agentbox replaced, newest first; `project` narrows them to one folder.
    public func mcpBackups(projectPath: String? = nil) async throws -> [MCPBackup] {
        let all = try MCPHistory.list(history: mcpHistoryDirectory)
        guard let projectPath else { return all }
        let prefix = URL(fileURLWithPath: projectPath).standardizedFileURL.path + "/"
        return all.filter { $0.file.hasPrefix(prefix) }
    }

    /// Puts a saved copy back. The file as it is now is saved first, so the restore can itself be
    /// undone. Agentbox's record of what it wrote is left alone: the next synchronization sees the
    /// restored entries as changed in the project and stops instead of overwriting them.
    @discardableResult
    public func restoreMCPBackup(_ id: String) async throws -> MCPBackup {
        guard let backup = try await mcpBackups().first(where: { $0.id == id }) else { throw SkillboxError.invalidInput("nie ma kopii \(id) — sprawdź `agentbox mcp backups`") }
        let fm = FileManager.default
        let target = URL(fileURLWithPath: backup.file)
        let copy = mcpHistoryDirectory.appending(path: backup.id)
        // Read and checked as text before anything is replaced — and before recording the current
        // file, which may push this very copy out of the history.
        _ = try SkillboxService.existingText(at: copy)
        let data = try Data(contentsOf: copy)
        if fm.fileExists(atPath: target.path) { try MCPHistory.record(previous: target, of: target, in: mcpHistoryDirectory) }
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try SkillboxStore.writeData(data, to: target, restricted: true)
        return backup
    }
}
