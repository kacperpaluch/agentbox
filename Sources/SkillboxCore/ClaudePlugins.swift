import Foundation

public enum ClaudePluginScope: String, CaseIterable, Identifiable, Sendable, Codable {
    case project, local
    public var id: String { rawValue }
    public var displayName: String { self == .project ? "Projekt — wspólne z zespołem" : "Tylko ten Mac" }
    /// Where Claude Code records an enabled plugin for this scope, relative to the project folder.
    public var settingsPath: String { self == .project ? ".claude/settings.json" : ".claude/settings.local.json" }
}

public struct ClaudePlugin: Identifiable, Hashable, Sendable {
    public var id: String
    public var scope: ClaudePluginScope
    public var enabled: Bool
    public init(id: String, scope: ClaudePluginScope, enabled: Bool) { self.id = id; self.scope = scope; self.enabled = enabled }
}

/// One selected library plugin, together with the answer synchronization needs: is it already
/// declared in this project? Project status counts the missing ones, so a plugin waiting to be
/// installed no longer hides behind a `synchronized` badge.
public struct ClaudePluginPreview: Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var plugin: String
    public var scope: ClaudePluginScope
    public var isInstalled: Bool
    public init(id: UUID, name: String, plugin: String, scope: ClaudePluginScope, isInstalled: Bool) {
        self.id = id; self.name = name; self.plugin = plugin; self.scope = scope; self.isInstalled = isInstalled
    }
}

/// What leaving a project or a library definition uninstalled through Claude Code, and where it
/// could not. A failure is reported here instead of thrown: a plugin Claude Code refuses to remove
/// must not keep a project in Agentbox.
public struct ClaudePluginRemoval: Sendable {
    public var removed: [(project: String, plugin: String)] = []
    public var failed: [(project: String, reason: String)] = []
}

/// One installed copy of a library plugin: the project it is installed in and the id Claude Code recorded.
struct ClaudePluginUpdate: Hashable, Sendable {
    var project: String
    var path: String
    var plugin: String
    var scope: ClaudePluginScope
}

extension SkillboxService {
    func claudeExecutable() throws -> String {
        if let claudeOverride { return claudeOverride }
        let fm = FileManager.default
        // An application launched from Finder inherits only /usr/bin:/bin:/usr/sbin:/sbin, so the
        // per-user install locations are searched explicitly rather than through PATH.
        let home = FileManager.default.homeDirectoryForCurrentUser
        var candidates = ["/opt/homebrew/bin/claude", "/usr/local/bin/claude", "/usr/bin/claude"]
        candidates += ["\(home.path)/.claude/local/claude", "\(home.path)/.local/bin/claude", "\(home.path)/bin/claude"]
        if let path = ProcessInfo.processInfo.environment["PATH"] { candidates += path.split(separator: ":").map { "\($0)/claude" } }
        if let executable = candidates.first(where: { fm.isExecutableFile(atPath: $0) }) { return executable }
        throw SkillboxError.commandFailed("Nie znaleziono Claude Code. Zainstaluj go lub upewnij się, że istnieje /opt/homebrew/bin/claude albo /usr/local/bin/claude.")
    }
    public func libraryClaudePlugins() async throws -> [ClaudePluginDefinition] {
        (try await store.catalog().claudePlugins ?? []).sorted { $0.name < $1.name }
    }

    public func addLibraryClaudePlugin(_ plugin: ClaudePluginDefinition) async throws {
        var catalog = try await store.catalog()
        var values = catalog.claudePlugins ?? []
        let stored = try Self.validated(plugin, among: values)
        values.append(stored); catalog.claudePlugins = values
        try await store.save(catalog)
    }

    /// Corrects a definition in place. The identity stays the same, so every project that already
    /// selected this plugin follows the correction instead of silently keeping the old identifier.
    public func updateLibraryClaudePlugin(_ plugin: ClaudePluginDefinition) async throws {
        var catalog = try await store.catalog()
        var values = catalog.claudePlugins ?? []
        guard let index = values.firstIndex(where: { $0.id == plugin.id }) else {
            throw SkillboxError.skillNotFound(plugin.name)
        }
        values[index] = try Self.validated(plugin, among: values.filter { $0.id != plugin.id })
        catalog.claudePlugins = values
        try await store.save(catalog)
    }

    /// Removes the definition and every selection pointing at it, and first uninstalls it from the
    /// projects that chose it. A plugin installed by hand stays: only a selected one is removed.
    @discardableResult
    public func deleteLibraryClaudePlugin(id: UUID) async throws -> ClaudePluginRemoval { try await deleteLibraryClaudePlugins(ids: [id]) }

    /// Every id is checked first, so a stale selection removes nothing.
    @discardableResult
    public func deleteLibraryClaudePlugins(ids: [UUID]) async throws -> ClaudePluginRemoval {
        let removed = Set(ids)
        var catalog = try await store.catalog()
        var values = catalog.claudePlugins ?? []
        if let missing = removed.first(where: { id in !values.contains { $0.id == id } }) { throw SkillboxError.skillNotFound(missing.uuidString) }
        var result = ClaudePluginRemoval()
        let configuration = try await store.configuration()
        for project in configuration.projects.sorted(by: { $0.name < $1.name }) {
            uninstallClaudePlugins(values.filter { removed.contains($0.id) }, project: project,
                                   selected: configuration.selections[project.id.uuidString]?.claudePluginIDs ?? [], into: &result)
        }
        values.removeAll { removed.contains($0.id) }
        catalog.claudePlugins = values
        var config = try await store.configuration()
        for key in config.selections.keys {
            guard var ids = config.selections[key]?.claudePluginIDs, ids.contains(where: removed.contains) else { continue }
            ids.removeAll { removed.contains($0) }
            config.selections[key]?.claudePluginIDs = ids
        }
        // One write for both files: a definition that vanished from the catalog while a project
        // still pointed at it would be a selection nothing can resolve.
        try await store.save(catalog, config)
        return result
    }

    /// A definition is only useful if Claude Code can act on it, so the identifier is checked here
    /// rather than at install time — an unusable entry never reaches the library in the first place.
    static func validated(_ plugin: ClaudePluginDefinition, among others: [ClaudePluginDefinition]) throws -> ClaudePluginDefinition {
        var stored = plugin
        stored.name = plugin.name.trimmingCharacters(in: .whitespacesAndNewlines)
        stored.plugin = plugin.plugin.trimmingCharacters(in: .whitespacesAndNewlines)
        stored.marketplace = plugin.marketplace.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !stored.name.isEmpty else { throw SkillboxError.invalidInput("podaj nazwę pluginu") }
        guard !stored.plugin.isEmpty else { throw SkillboxError.invalidInput("podaj identyfikator pluginu") }
        guard !others.contains(where: { $0.plugin == stored.plugin && $0.scope == stored.scope }) else {
            throw SkillboxError.duplicateSkill(stored.plugin)
        }
        guard !others.contains(where: { $0.name.caseInsensitiveCompare(stored.name) == .orderedSame }) else {
            throw SkillboxError.invalidInput("plugin o nazwie \(stored.name) już jest w bibliotece")
        }
        return stored
    }

    /// Brings a project's plugins in line with its selection: uninstalls the library plugins chosen
    /// at the last synchronization and unticked since, then installs the missing ones. Claude Code
    /// writes its own `.claude/settings.json`, which the sync backup does not cover, so the two
    /// settings files are snapshotted here and put back if any plugin fails: a half-applied selection
    /// would otherwise survive a rolled-back synchronization. The CLI's own cache keeps the
    /// downloaded plugin, and installing again is idempotent, so a retry costs nothing.
    public func applyLibraryClaudePlugins(projectPath: String, ids: [UUID]) async throws {
        let definitions = try await store.catalog().claudePlugins ?? []
        let selected = definitions.filter { ids.contains($0.id) }
        let project = URL(fileURLWithPath: projectPath).standardizedFileURL
        let recorded = try Self.pluginManifest(project)
        let dropped = definitions.filter { recorded.contains($0.id) && !ids.contains($0.id) }
        guard !selected.isEmpty || !dropped.isEmpty || !recorded.isEmpty else { return }
        // Claude Code's CLI needs about 3.5 s per plugin even when it is already installed, and this
        // runs for every project on every synchronization. The project's settings and Claude's own
        // install record already answer the question — the same answer `previewClaudePlugins`
        // gives — so only a plugin that is genuinely missing costs a process.
        let declared = try claudePlugins(projectPath: projectPath)
        let present = try installedClaudePlugins(projectPath: projectPath)
        let missing = selected.filter { !Self.isReady($0, declared: declared, present: present) }
        // The id and scope Claude Code recorded, not the definition's spelling.
        let unwanted = present.filter { entry in dropped.contains { Self.isDeclared($0, among: [entry]) } }
        if !missing.isEmpty || !unwanted.isEmpty {
            let snapshot = try FileRollback(files: Self.claudeSettingsFiles(project))
            try snapshot.perform {
                for entry in unwanted { try uninstallClaudePlugin(project: project, plugin: entry.id, scope: entry.scope) }
                for item in missing {
                    try installClaudePlugin(projectPath: projectPath, marketplace: item.marketplace, plugin: item.plugin, scope: item.scope)
                }
            }
        }
        try Self.writePluginManifest(selected.map(\.id), project: project)
    }

    /// Uninstalls `candidates` from one project where Claude Code recorded them, limited to those the
    /// project selected or Agentbox installed there (its plugin manifest). A plugin installed by hand
    /// is never among them. Errors go to `result`, and the project is skipped when its folder is gone,
    /// because `claude plugin uninstall --scope project` has to run inside it.
    func uninstallClaudePlugins(_ candidates: [ClaudePluginDefinition], project: Project, selected: [UUID], into result: inout ClaudePluginRemoval) {
        guard Self.projectFolderExists(project.path) else { return }
        let url = URL(fileURLWithPath: project.path).standardizedFileURL
        do {
            let recorded = try Self.pluginManifest(url)
            let chosen = candidates.filter { selected.contains($0.id) || recorded.contains($0.id) }
            guard !chosen.isEmpty else { return }
            let present = try installedClaudePlugins(projectPath: project.path)
            var forgotten = Set<UUID>()
            for definition in chosen {
                guard let entry = present.first(where: { Self.isDeclared(definition, among: [$0]) }) else { forgotten.insert(definition.id); continue }
                do {
                    try uninstallClaudePlugin(project: url, plugin: entry.id, scope: entry.scope)
                    result.removed.append((project.name, entry.id)); forgotten.insert(definition.id)
                } catch { result.failed.append((project.name, "\(entry.id): \(error.localizedDescription)")) }
            }
            let left = recorded.filter { !forgotten.contains($0) }
            if left != recorded { try Self.writePluginManifest(left, project: url) }
        } catch { result.failed.append((project.name, error.localizedDescription)) }
    }

    /// The library plugins the last synchronization left selected in this project — what a later one
    /// may uninstall. It sits in `.skillbox/`, which Git never sees, because Claude Code's install
    /// record it stands for belongs to this Mac too.
    static func pluginManifestURL(_ project: URL) -> URL { project.appending(path: ".skillbox/plugins-manifest.json") }

    static func pluginManifest(_ project: URL) throws -> [UUID] {
        let url = pluginManifestURL(project)
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try JSONDecoder().decode([UUID].self, from: Data(contentsOf: url))
    }

    static func writePluginManifest(_ ids: [UUID], project: URL) throws {
        let url = pluginManifestURL(project)
        let sorted = ids.sorted { $0.uuidString < $1.uuidString }
        guard try pluginManifest(project) != sorted else { return }
        guard !sorted.isEmpty else {
            try FileManager.default.removeItem(at: url)
            removeIfEmpty(url.deletingLastPathComponent())
            return
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(sorted).write(to: url, options: .atomic)
    }

    /// Installed copies of library plugins that `claude plugin update` can refresh. Synchronization
    /// only installs what is missing (see `applyLibraryClaudePlugins`), so without this a plugin
    /// stayed at the version first installed. `ids == nil` means every library plugin.
    func claudePluginUpdates(ids: [UUID]?) async throws -> [ClaudePluginUpdate] {
        let definitions = (try await store.catalog().claudePlugins ?? []).filter { ids?.contains($0.id) ?? true }
        let config = try await store.configuration()
        var result: [ClaudePluginUpdate] = []
        for project in config.resolvedProjects.sorted(by: { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) {
            let selected = config.selections[project.id.uuidString]?.claudePluginIDs ?? []
            let wanted = definitions.filter { selected.contains($0.id) }
            guard !wanted.isEmpty else { continue }
            let present = try installedClaudePlugins(projectPath: project.path)
            for definition in wanted {
                // The recorded `plugin@marketplace` id, not the definition's spelling, which may lack the marketplace.
                guard let installed = present.first(where: { Self.isDeclared(definition, among: [$0]) }) else { continue }
                result.append(ClaudePluginUpdate(project: project.name, path: project.path, plugin: installed.id, scope: installed.scope))
            }
        }
        return result
    }

    /// Refreshes the marketplaces first — `claude plugin update` compares against the catalog it
    /// already has — then updates each installed copy. Stops at the first failure: what was updated
    /// stays updated, and running it again repeats only what is left.
    public func updateClaudePlugins(ids: [UUID]? = nil) async throws -> [String] {
        let updates = try await claudePluginUpdates(ids: ids)
        guard !updates.isEmpty else { return [] }
        let executable = try claudeExecutable()
        var refreshed = Set<String>()
        for update in updates {
            guard let marketplace = update.plugin.split(separator: "@").dropFirst().first.map(String.init),
                  refreshed.insert(marketplace).inserted else { continue }
            _ = try ProcessRunner.run(executable, ["plugin", "marketplace", "update", marketplace], cwd: URL(fileURLWithPath: update.path))
        }
        var lines: [String] = []
        for update in updates {
            let project = URL(fileURLWithPath: update.path).standardizedFileURL
            let snapshot = try FileRollback(files: Self.claudeSettingsFiles(project))
            var output = ""
            try snapshot.perform {
                output = try ProcessRunner.run(executable, ["plugin", "update", update.plugin, "--scope", update.scope.rawValue, "--yes"], cwd: project)
            }
            // The CLI prints a "Checking for updates…" line first; the last line is the result.
            lines.append("\(update.project): \(output.split(separator: "\n").last.map(String.init) ?? update.plugin)")
        }
        return lines
    }

    static func claudeSettingsFiles(_ project: URL) -> [URL] {
        ClaudePluginScope.allCases.map { project.appending(path: $0.settingsPath) }
    }

    /// Which of a project's selected plugins Claude Code already knows about. Used by the sync
    /// preview and by the project status, so both answer the question the same way.
    public func previewClaudePlugins(projectPath: String, ids: [UUID]) async throws -> [ClaudePluginPreview] {
        let selected = (try await store.catalog().claudePlugins ?? []).filter { ids.contains($0.id) }
        guard !selected.isEmpty else { return [] }
        let declared = try claudePlugins(projectPath: projectPath)
        let present = try installedClaudePlugins(projectPath: projectPath)
        return selected
            .map { ClaudePluginPreview(id: $0.id, name: $0.name, plugin: $0.plugin, scope: $0.scope, isInstalled: Self.isReady($0, declared: declared, present: present)) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// A declaration in `settings.json` travels with the project (Git, another Mac, a copy), but the
    /// plugin itself lives in Claude Code's cache on this Mac. Only both together are a working
    /// plugin, so a declared one missing from the install record still goes to `claude plugin install`.
    /// A plugin switched off in settings is left alone: installing it again could switch it back on.
    static func isReady(_ definition: ClaudePluginDefinition, declared: [ClaudePlugin], present: [ClaudePlugin]) -> Bool {
        guard isDeclared(definition, among: declared) else { return false }
        return isDeclared(definition, among: present) || isDeclared(definition, among: declared.filter { !$0.enabled })
    }

    /// The plugins Claude Code recorded as installed for this project in
    /// `~/.claude/plugins/installed_plugins.json`. No file means nothing is installed on this Mac.
    func installedClaudePlugins(projectPath: String) throws -> [ClaudePlugin] {
        let file = claudeHome.appending(path: ".claude/plugins/installed_plugins.json")
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        guard let root = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any],
              let plugins = root["plugins"] as? [String: Any] else {
            throw SkillboxError.invalidInput("\(file.path) ma nieznany format")
        }
        // Claude records the real path (/tmp is /private/tmp), so both sides are resolved.
        let project = URL(fileURLWithPath: projectPath).resolvingSymlinksInPath().path
        return plugins.flatMap { name, value -> [ClaudePlugin] in
            ((value as? [[String: Any]]) ?? []).compactMap { entry in
                guard let path = entry["projectPath"] as? String,
                      URL(fileURLWithPath: path).resolvingSymlinksInPath().path == project,
                      let scope = (entry["scope"] as? String).flatMap(ClaudePluginScope.init(rawValue:)) else { return nil }
                return ClaudePlugin(id: name, scope: scope, enabled: true)
            }
        }
    }

    /// Claude Code keys its settings by `plugin@marketplace`, but a definition may name only the
    /// plugin. Both spellings must resolve to the same entry, otherwise a project would report a
    /// pending install forever. A declared-but-disabled plugin counts as installed: reinstalling
    /// would not enable it, and reporting it as missing would never stop.
    static func isDeclared(_ definition: ClaudePluginDefinition, among installed: [ClaudePlugin]) -> Bool {
        let identifier = definition.plugin.trimmingCharacters(in: .whitespacesAndNewlines)
        return installed.contains { entry in
            guard entry.scope == definition.scope else { return false }
            return entry.id == identifier || entry.id.split(separator: "@").first.map(String.init) == identifier
        }
    }

    /// Claude Code owns these settings. Agentbox reads them directly for the project view but asks
    /// Claude's CLI to install, enable or remove plugins so its cache and dependency graph remain
    /// authoritative.
    public func claudePlugins(projectPath: String) throws -> [ClaudePlugin] {
        let project = URL(fileURLWithPath: projectPath).standardizedFileURL
        var result: [ClaudePlugin] = []
        for scope in ClaudePluginScope.allCases {
            let file = project.appending(path: scope.settingsPath)
            guard FileManager.default.fileExists(atPath: file.path) else { continue }
            // A damaged settings file is reported, not shown as "no plugins installed".
            guard let root = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any] else {
                throw SkillboxError.invalidInput("\(file.path) nie jest obiektem JSON")
            }
            guard let enabled = root["enabledPlugins"] as? [String: Any] else { continue }
            result += enabled.compactMap { name, value in
                guard let isEnabled = Self.enabledFlag(value) else { return nil }
                return ClaudePlugin(id: name, scope: scope, enabled: isEnabled)
            }
        }
        return result.sorted { ($0.scope.rawValue, $0.id) < ($1.scope.rawValue, $1.id) }
    }

    /// Claude Code writes `true`/`false` today, but the key is its own and richer forms exist in the
    /// wild — an object carrying configuration, or a string from a hand-edited file. Anything named
    /// under `enabledPlugins` is a plugin this project declares, so an unrecognized shape is listed
    /// as enabled rather than dropped without a word. Only an explicit null is skipped.
    static func enabledFlag(_ value: Any) -> Bool? {
        switch value {
        case is NSNull: return nil
        case let flag as Bool: return flag
        case let object as [String: Any]: return Self.enabledFlag(object["enabled"] ?? true) ?? true
        case let text as String: return !["false", "off", "no", "0", "disabled"].contains(text.lowercased())
        default: return true
        }
    }

    private func installClaudePlugin(projectPath: String, marketplace: String?, plugin: String, scope: ClaudePluginScope) throws {
        let source = marketplace?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let identifier = plugin.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !identifier.isEmpty else { throw SkillboxError.invalidInput("podaj nazwę pluginu") }
        let project = URL(fileURLWithPath: projectPath).standardizedFileURL
        guard FileManager.default.fileExists(atPath: project.path) else { throw SkillboxError.projectNotFound(projectPath) }
        let executable = try claudeExecutable()
        if !source.isEmpty { _ = try ProcessRunner.run(executable, ["plugin", "marketplace", "add", source, "--scope", scope.rawValue], cwd: project) }
        // `--yes` matters for a plugin whose marketplace installs it by running a command: the CLI
        // requires it whenever stdin is not a terminal, and Agentbox always runs it without one.
        _ = try ProcessRunner.run(executable, ["plugin", "install", identifier, "--scope", scope.rawValue, "--yes"], cwd: project)
    }

    /// The mirror of `installClaudePlugin`: Claude Code removes its own record and settings entry.
    /// `--scope project` acts on the folder it runs in, so it runs there, with the settings guarded.
    private func uninstallClaudePlugin(project: URL, plugin: String, scope: ClaudePluginScope) throws {
        let executable = try claudeExecutable()
        let snapshot = try FileRollback(files: Self.claudeSettingsFiles(project))
        try snapshot.perform {
            _ = try ProcessRunner.run(executable, ["plugin", "uninstall", plugin, "--scope", scope.rawValue, "--yes"], cwd: project)
        }
    }
}
