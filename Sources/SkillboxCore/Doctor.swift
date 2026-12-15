import Foundation

/// Leftovers in the coding clients' own configuration on this Mac: entries for folders that are
/// gone, plugins nobody can uninstall any more, unused marketplaces and old copies of settings.
/// Reading them is safe; removing them is left to the clients' own commands where they have one.
public struct DoctorReport: Codable, Sendable, Equatable {
    public struct OrphanPlugin: Codable, Sendable, Equatable {
        public var plugin: String
        public var project: String
    }
    /// `~/.claude.json` projects whose folder is gone; `claude purge` removes them.
    public var claudeProjects: [String] = []
    /// `[projects."…"]` in `~/.codex/config.toml` whose folder is gone. Codex has no command for it.
    public var codexProjects: [String] = []
    /// Plugins installed for a folder that is gone. `claude plugin uninstall --scope project` must
    /// run inside that folder, so no command can remove them any more.
    public var orphanPlugins: [OrphanPlugin] = []
    /// Marketplaces no installed plugin comes from; `claude plugin marketplace remove` removes them.
    public var unusedMarketplaces: [String] = []
    /// `~/.claude/plugins/data/<plugin>-<marketplace>` of plugins installed nowhere.
    public var orphanPluginData: [String] = []
    /// Old copies (`*.bak*`, `*.ccr-*`) next to the clients' settings.
    public var backupCopies: [String] = []

    public var isEmpty: Bool { self == DoctorReport() }
}

extension SkillboxService {
    /// Claude Code adds its own marketplace by itself; removing it would only make it come back.
    static let builtInMarketplaces: Set<String> = ["claude-plugins-official"]

    public static func doctor(home: URL) throws -> DoctorReport {
        var report = DoctorReport()
        let missing: (String) -> Bool = { !projectFolderExists($0) }

        if let root = try jsonObject(home.appending(path: ".claude.json")) {
            report.claudeProjects = ((root["projects"] as? [String: Any]) ?? [:]).keys.filter(missing).sorted()
        }

        let codex = home.appending(path: ".codex/config.toml")
        if FileManager.default.fileExists(atPath: codex.path) {
            report.codexProjects = codexProjects(try existingText(at: codex)).filter(missing).sorted()
        }

        let plugins = home.appending(path: ".claude/plugins")
        var installed = Set<String>()
        if let root = try jsonObject(plugins.appending(path: "installed_plugins.json")) {
            for (id, value) in (root["plugins"] as? [String: Any]) ?? [:] {
                installed.insert(id)
                for entry in (value as? [[String: Any]]) ?? [] {
                    guard let path = entry["projectPath"] as? String, missing(path) else { continue }
                    report.orphanPlugins.append(.init(plugin: id, project: path))
                }
            }
        }
        report.orphanPlugins.sort { ($0.project, $0.plugin) < ($1.project, $1.plugin) }

        if let known = try jsonObject(plugins.appending(path: "known_marketplaces.json")) {
            let used = Set(installed.compactMap { $0.split(separator: "@").dropFirst().first.map(String.init) })
            report.unusedMarketplaces = known.keys.filter { !used.contains($0) && !builtInMarketplaces.contains($0) }.sorted()
        }

        // Claude Code names the folder after the plugin id with `@` turned into `-`.
        let dataNames = Set(installed.map { $0.replacingOccurrences(of: "@", with: "-") })
        report.orphanPluginData = try entries(in: plugins.appending(path: "data"))
            .filter { !dataNames.contains($0) }.map { plugins.appending(path: "data/\($0)").path }

        let isCopy: (String) -> Bool = { $0.contains(".bak") || $0.contains(".ccr-") }
        for folder in [".claude", ".claude/plugins", ".codex", ".config/opencode"].map({ home.appending(path: $0) }) {
            report.backupCopies += try entries(in: folder).filter(isCopy).map { folder.appending(path: $0).path }
        }
        report.backupCopies += try entries(in: home).filter { $0.hasPrefix(".claude.json.") && isCopy($0) }.map { home.appending(path: $0).path }
        report.backupCopies.sort()
        return report
    }

    /// Removes what `doctor` found and the clients themselves can remove: Claude projects without a
    /// folder (`claude purge`, which also deletes their transcripts) and unused marketplaces. A
    /// project on an external disk is skipped: an unmounted volume looks exactly like a deleted
    /// folder. One refusal does not stop the rest.
    public func doctorFix(home: URL) throws -> (done: [String], failed: [(item: String, reason: String)]) {
        let report = try Self.doctor(home: home)
        var done: [String] = [], failed: [(item: String, reason: String)] = []
        guard !report.claudeProjects.isEmpty || !report.unusedMarketplaces.isEmpty else { return ([], []) }
        let executable = try claudeExecutable()
        for path in report.claudeProjects {
            guard !path.hasPrefix("/Volumes/") else { done.append("Pominięto \(path) — dysk zewnętrzny może być tylko odłączony"); continue }
            do { _ = try ProcessRunner.run(executable, ["purge", path, "--yes"]); done.append("claude purge \(path)") }
            catch { failed.append((path, error.localizedDescription)) }
        }
        for name in report.unusedMarketplaces {
            do { _ = try ProcessRunner.run(executable, ["plugin", "marketplace", "remove", name]); done.append("claude plugin marketplace remove \(name)") }
            catch { failed.append((name, error.localizedDescription)) }
        }
        return (done, failed)
    }

    /// A missing file is nothing to report; an unreadable one is an error, not an empty answer.
    private static func jsonObject(_ url: URL) throws -> [String: Any]? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard let root = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any] else {
            throw SkillboxError.invalidInput("\(url.path) ma nieznany format")
        }
        return root
    }

    private static func entries(in folder: URL) throws -> [String] {
        guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    }

    /// The paths of `[projects."…"]` and `[projects.'…']` tables.
    /// shortcut: unescapes only `\\` and `\"`, enough for paths; use a TOML parser if one ever lands here.
    static func codexProjects(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            guard let match = line.trimmingCharacters(in: .whitespaces).wholeMatch(of: /\[projects\.(?:"((?:[^"\\]|\\.)*)"|'([^']*)')\]/) else { return nil }
            if let literal = match.output.2 { return String(literal) }
            return match.output.1.map { String($0).replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\\\", with: "\\") }
        }
    }
}
