import CryptoKit
import Foundation

public actor SkillboxStore {
    public let root: URL
    public var skillsDirectory: URL { root.appending(path: "skills") }
    private var catalogURL: URL { root.appending(path: "catalog.json") }
    private var localURL: URL { root.appending(path: "projects.local.json") }
    nonisolated private var mcpURL: URL { root.appending(path: "mcp.json") }
    nonisolated private var docsURL: URL { root.appending(path: "docs.json") }
    nonisolated private var selectionsURL: URL { root.appending(path: "selections.json") }
    nonisolated private var secretsURL: URL { root.appending(path: "mcp-secrets.json") }
    private var snapshotsDirectory: URL { root.appending(path: ".agentbox-snapshots") }
    private let fm = FileManager.default
    private let encoder: JSONEncoder
    private let decoder = JSONDecoder()

    public init(root: URL? = nil) throws {
        self.root = root ?? FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support/Skillbox")
        encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601; decoder.dateDecodingStrategy = .iso8601
        try fm.createDirectory(at: self.root, withIntermediateDirectories: true)
        try fm.createDirectory(at: self.root.appending(path: "skills"), withIntermediateDirectories: true)
    }

    public func catalog() throws -> Catalog {
        var value = try read(catalogURL, fallback: Catalog())
        value.storedVersion = try version(of: [catalogURL])
        return value
    }
    /// `projects.local.json` and `selections.json` are read as one value.
    ///
    /// They are separate files because they answer different questions: the first is this Mac's own
    /// record — where each project lives on disk — while the second says only what is attached
    /// where, in bare ids that mean nothing outside the library. Nothing above this line has any
    /// reason to know they are two files; every `save` overload writes both together.
    public func configuration() throws -> LocalConfiguration {
        var config: LocalConfiguration = try read(localURL, fallback: LocalConfiguration())
        config.selections = try read(selectionsURL, fallback: SelectionsConfiguration()).selections
        config.selections = try Self.withLegacyAttachments(config.selections, local: localURL, mcp: mcpURL, docs: docsURL, persisted: selectionsURL, fm: fm)
        // Reading a pre-0.47.0 library *is* the migration: a project that followed its folder gets
        // a copy of the folder's selection and is marked as owning it, and the first save writes
        // that shape out. A 0.45.x build opening the result sees a project with its own settings,
        // so it reads the same choice and does not remove anything from the project.
        Self.migrateFolderInheritance(&config)
        // 0.48.0 made a selection a plain list: a tag no longer assigns anything, so a library that
        // still stores one is expanded here into exactly what it resolved to. The old fields stay in
        // the model and are cleared, which a 0.45.x build reads as the same choice.
        if Self.needsDirectSelectionMigration(config.selections) || !config.projectDefaults.legacyTags.isEmpty {
            let catalog = try read(catalogURL, fallback: Catalog())
            let mcp = try read(mcpURL, fallback: MCPConfiguration())
            let docs = try read(docsURL, fallback: DocsConfiguration())
            for key in config.selections.keys {
                guard let value = config.selections[key] else { continue }
                config.selections[key] = try Self.directSelection(value, skills: catalog.skills, servers: mcp.servers, docs: docs.docs)
            }
            config.projectDefaults = try Self.directSelection(config.projectDefaults, skills: catalog.skills, servers: mcp.servers, docs: docs.docs)
        }
        // Selections left behind by projects and folders that no longer exist are harmless — nothing
        // reads them — but they inflate the tag list and make every count in the UI lie. Dropping
        // them here means the next save writes a file that holds only real places.
        config.selections = Self.withoutOrphanSelections(config.selections, projects: config.projects, roots: config.roots)
        // 0.49.0 made the clients one Mac-wide setting. Every selection carries the full enabled
        // list so a 0.48.x build reads the same clients and does not remove their files.
        Self.applyEnabledTools(to: &config)
        config.storedVersion = try version(of: [localURL, selectionsURL])
        return config
    }

    /// Only `global`, a project id and a folder id name a place. Anything else is a record of a
    /// project removed by a version that forgot to take its selection with it.
    static func withoutOrphanSelections(_ selections: [String: AttachmentSelection], projects: [Project], roots: [ProjectRoot]) -> [String: AttachmentSelection] {
        let known = Set(projects.map { $0.id.uuidString })
            .union(roots.map { $0.id.uuidString })
            .union([SelectionTarget.global.storageKey])
        return selections.filter { known.contains($0.key) }
    }

    /// Up to 0.46.0 a project in a parent folder could take the folder's selection, `.gitignore`
    /// choice and global-MCP opt-outs instead of its own. That is gone: every project owns its
    /// selection. A follower therefore starts with a copy of exactly what it used, and keeps the
    /// folder only as a group. The folder's own record is left in place for an older build.
    static func migrateFolderInheritance(_ config: inout LocalConfiguration) {
        var selections = config.selections
        for index in config.projects.indices {
            let project = config.projects[index]
            guard project.overridesRoot != true, let rootID = project.rootID,
                  let root = config.roots.first(where: { $0.id == rootID }) else { continue }
            selections[project.id.uuidString] = selections[rootID.uuidString] ?? AttachmentSelection()
            // A follower's own value was never read: 0.45.x always took the folder's.
            config.projects[index].manageGitignore = root.manageGitignore
            config.projects[index].overridesRoot = true
        }
        config.selections = selections
    }

    static func needsDirectSelectionMigration(_ selections: [String: AttachmentSelection]) -> Bool {
        selections.values.contains { !$0.legacyTags.isEmpty }
    }

    /// Expands the old tag-based assignment into the list it resolved to, then clears the fields
    /// that are no longer read. Running it twice is harmless: an expanded selection has no tags left.
    static func directSelection(_ selection: AttachmentSelection, skills: [Skill], servers: [MCPServer], docs: [AgentDoc]) throws -> AttachmentSelection {
        var result = selection
        let skillTags = Set(selection.legacyTags.skillTags.map { $0.lowercased() })
        let taggedSkills = skills.filter { !skillTags.isDisjoint(with: $0.tags.map { $0.lowercased() }) }.map(\.id)
        result.skillIDs = Array(Set(selection.skillIDs).union(taggedSkills).subtracting(Set(selection.legacyTags.excludedSkillIDs))).sorted()

        let serverTags = Set(selection.legacyTags.serverTags.map { $0.lowercased() })
        let taggedServers = servers.filter { !serverTags.isDisjoint(with: ($0.tags ?? []).map { $0.lowercased() }) }.map(\.id)
        result.serverIDs = Array(Set(selection.serverIDs).union(taggedServers)).sorted { $0.uuidString < $1.uuidString }

        let docTags = Set(selection.legacyTags.docTags.map { $0.lowercased() })
        let taggedDocs = docs.filter { !docTags.isDisjoint(with: $0.tags.map { $0.lowercased() }) }.map(\.id)
        let chosenDocs = Set(selection.docIDs).union(taggedDocs)
        guard chosenDocs.count <= 1 else {
            throw SkillboxError.docConflict("do jednego wyboru pasuje więcej niż jeden dokument: \(chosenDocs.sorted().joined(separator: ", ")) — AGENTS.md może mieć tylko jedną treść naraz. Wybierz jeden tag albo jeden dokument wprost")
        }
        result.docIDs = Array(chosenDocs)

        result.legacyTags = LegacyTagSelection()
        return result
    }

    /// Attachments as they were stored before 0.17.0, when every project and folder carried its own
    /// `tools`, `skillIDs`, `tags` and `excludedSkillIDs` inside `projects.local.json`.
    ///
    /// `Project.CodingKeys` deliberately ignores those keys now, so without this a library written
    /// by an older version opened with every project attached to nothing — and the first
    /// synchronization then treated the skills already installed in the user's repositories as
    /// entries to remove. Reading them back is the whole migration: the values are merged only
    /// where `selections.json` has nothing to say, so a half-migrated library is repaired too, and
    /// the first save writes them out in the current shape.
    static func withLegacyAttachments(_ selections: [String: AttachmentSelection], local: URL, mcp: URL, docs: URL, persisted: URL, fm: FileManager) throws -> [String: AttachmentSelection] {
        func object(_ url: URL) throws -> [String: Any]? {
            guard fm.fileExists(atPath: url.path) else { return nil }
            // Refusing to read a broken file is deliberate — proceeding as if it held nothing would
            // tell a pre-0.17 library it has no assignments, which is how skills got deleted from
            // projects in the first place. The message has to name the file, because this is now on
            // the path that lists projects: without it the user sees a raw parser error and no clue
            // which file to restore from `Kopie zapasowe`.
            guard let data = try? Data(contentsOf: url),
                  let value = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                throw SkillboxError.invalidInput("nie można odczytać \(url.lastPathComponent) — plik nie jest poprawnym JSON-em. Przywróć go w `Kopie zapasowe`, zanim Agentbox zmieni cokolwiek w projektach")
            }
            return value
        }
        let fields = (try object(persisted)?["selections"] as? [String: [String: Any]]) ?? [:]
        // Missing and deliberately empty are different. Once a field has been saved in the
        // current format, even [] wins over stale legacy data left in another file.
        func missing(_ id: String, _ field: String) -> Bool { fields[id]?[field] == nil }
        var merged = selections
        // Merged field by field, never whole selections: a library half-migrated by an upgrade that
        // only rewrote some of the files must come out complete, not with the first source winning.
        func fill(_ id: String, _ apply: (inout AttachmentSelection) -> Void) {
            var selection = merged[id] ?? AttachmentSelection()
            apply(&selection)
            merged[id] = selection
        }
        if let root = try object(local) {
            for key in ["projects", "projectRoots"] {
                for entry in (root[key] as? [[String: Any]]) ?? [] {
                    guard let id = entry["id"] as? String else { continue }
                    let tools = ((entry["tools"] as? [String]) ?? []).compactMap(Tool.init(rawValue:))
                    let skillIDs = (entry["skillIDs"] as? [String]) ?? []
                    let tags = (entry["tags"] as? [String]) ?? []
                    let excluded = (entry["excludedSkillIDs"] as? [String]) ?? []
                    guard !tools.isEmpty || !skillIDs.isEmpty || !tags.isEmpty || !excluded.isEmpty else { continue }
                    fill(id) { selection in
                        if missing(id, "tools") { selection.tools = tools }
                        if missing(id, "skillIDs") { selection.skillIDs = skillIDs }
                        if missing(id, "skillTags") { selection.legacyTags.skillTags = tags }
                        if missing(id, "excludedSkillIDs") { selection.legacyTags.excludedSkillIDs = excluded }
                    }
                }
            }
            // This Mac's own choice lived on the configuration itself, not on any project.
            let globalTools = ((root["globalTools"] as? [String]) ?? []).compactMap(Tool.init(rawValue:))
            let globalSkills = (root["globalSkillIDs"] as? [String]) ?? []
            let globalTags = (root["globalTags"] as? [String]) ?? []
            if !globalTools.isEmpty || !globalSkills.isEmpty || !globalTags.isEmpty {
                fill(SelectionTarget.global.storageKey) { selection in
                    if missing(SelectionTarget.global.storageKey, "tools") { selection.tools = globalTools }
                    if missing(SelectionTarget.global.storageKey, "skillIDs") { selection.skillIDs = globalSkills }
                    if missing(SelectionTarget.global.storageKey, "skillTags") { selection.legacyTags.skillTags = globalTags }
                }
            }
        }
        // Server and document assignments lived in their own files, keyed by the same selection id.
        if let root = try object(mcp) {
            for (id, values) in (root["projectServerIDs"] as? [String: [String]]) ?? [:] {
                let ids = values.compactMap(UUID.init(uuidString:))
                if !ids.isEmpty { fill(id) { if missing(id, "serverIDs") { $0.serverIDs = ids } } }
            }
            for (id, tags) in (root["projectServerTags"] as? [String: [String]]) ?? [:] where !tags.isEmpty {
                fill(id) { if missing(id, "serverTags") { $0.legacyTags.serverTags = tags } }
            }
        }
        if let root = try object(docs) {
            for (id, values) in (root["projectDocIDs"] as? [String: [String]]) ?? [:] where !values.isEmpty {
                fill(id) { if missing(id, "docIDs") { $0.docIDs = values } }
            }
            for (id, tags) in (root["projectDocTags"] as? [String: [String]]) ?? [:] where !tags.isEmpty {
                fill(id) { if missing(id, "docTags") { $0.legacyTags.docTags = tags } }
            }
        }
        return merged
    }
    public func mcpConfiguration() throws -> MCPConfiguration {
        var value = try read(mcpURL, fallback: MCPConfiguration())
        // Opting a project out of a client's own global servers was removed in 0.46.0. The fields
        // still decode, but nothing reads them any more, so they are dropped here and the next save
        // writes a file without them.
        value.projectDisabledGlobalServers = nil
        value.defaultDisabledGlobalServers = nil
        value.storedVersion = try version(of: [mcpURL])
        return value
    }
    public func docsConfiguration() throws -> DocsConfiguration {
        var value = try read(docsURL, fallback: DocsConfiguration())
        value.storedVersion = try version(of: [docsURL])
        return value
    }

    /// What `files` hold right now, as one fingerprint.
    private func version(of files: [URL]) throws -> StoredVersion {
        var hasher = SHA256()
        for file in files {
            hasher.update(data: Data(file.lastPathComponent.utf8))
            if fm.fileExists(atPath: file.path) { hasher.update(data: Data([1])); hasher.update(data: try Data(contentsOf: file)) }
            else { hasher.update(data: Data([0])) }
        }
        return StoredVersion(digest: hasher.finalize().map { String(format: "%02x", $0) }.joined())
    }

    /// Refuses a save whose value was read from bytes that are no longer on disk.
    private func requireUnchanged(_ checks: [(StoredVersion, [URL])]) throws {
        for (stored, files) in checks {
            guard let expected = stored.digest else { continue }
            guard try version(of: files).digest == expected else {
                throw SkillboxError.commandFailed("biblioteka zmieniła się w trakcie tej operacji (inne okno albo polecenie agentbox) — nic nie zapisano, odśwież widok i spróbuj ponownie")
            }
        }
    }
    private var localFiles: [URL] { [localURL, selectionsURL] }

    public func save(_ catalog: Catalog) throws {
        try requireUnchanged([(catalog.storedVersion, [catalogURL])])
        try snapshotLibrary(); try atomicWrite(catalog, to: catalogURL)
    }
    public func save(_ config: LocalConfiguration) throws {
        try requireUnchanged([(config.storedVersion, localFiles)])
        try snapshotLibrary(); try writeTogether(localWrites(config))
    }

    /// The two halves of a `LocalConfiguration`, encoded. Split out so every overload below writes
    /// both files and no caller can accidentally persist the projects without their attachments.
    private func localWrites(_ config: LocalConfiguration) throws -> [(data: Data, url: URL)] {
        var stored = config
        Self.applyEnabledTools(to: &stored)
        var selections = SelectionsConfiguration()
        selections.selections = stored.selections
        return [(try encoder.encode(stored), localURL), (try encoder.encode(selections), selectionsURL)]
    }

    /// Rewrites the tools field of every selection to the Mac-wide list. No editor offers a
    /// per-project choice any more, and an older build reads this field as the project's clients.
    static func applyEnabledTools(to config: inout LocalConfiguration) {
        let active = config.activeTools
        for key in config.selections.keys { config.selections[key]?.tools = active }
        config.projectDefaults.tools = active
    }
    public func save(_ config: MCPConfiguration) throws { try save(configuration(), config) }
    public func save(_ config: DocsConfiguration) throws { try save(configuration(), config) }

    /// One user action that touches two files takes one snapshot and either applies both writes
    /// or neither. Saving them separately burned two of the ten snapshot slots and could leave the
    /// catalog and the project list disagreeing when the second write failed.
    public func save(_ catalog: Catalog, _ config: LocalConfiguration) throws {
        try requireUnchanged([(catalog.storedVersion, [catalogURL]), (config.storedVersion, localFiles)])
        try snapshotLibrary()
        try writeTogether([(try encoder.encode(catalog), catalogURL)] + (try localWrites(config)))
    }

    public func save(_ config: LocalConfiguration, _ mcp: MCPConfiguration) throws {
        try requireUnchanged([(config.storedVersion, localFiles), (mcp.storedVersion, [mcpURL])])
        try snapshotLibrary()
        try writeTogether((try localWrites(config)) + [(try encoder.encode(mcp), mcpURL)])
    }

    public func save(_ config: LocalConfiguration, _ docs: DocsConfiguration) throws {
        try requireUnchanged([(config.storedVersion, localFiles), (docs.storedVersion, [docsURL])])
        try snapshotLibrary()
        try writeTogether((try localWrites(config)) + [(try encoder.encode(docs), docsURL)])
    }

    /// Used where one user action touches a project's own record plus both side-table assignments
    /// (MCP servers and docs) — same one-snapshot reasoning as the two-file overloads above.
    public func save(_ config: LocalConfiguration, _ mcp: MCPConfiguration, _ docs: DocsConfiguration) throws {
        try requireUnchanged([(config.storedVersion, localFiles), (mcp.storedVersion, [mcpURL]), (docs.storedVersion, [docsURL])])
        try snapshotLibrary()
        try writeTogether((try localWrites(config)) + [(try encoder.encode(mcp), mcpURL), (try encoder.encode(docs), docsURL)])
    }

    /// An import adds skills, plugins, servers and documents in one step, without touching where
    /// anything is used — the same one-snapshot, all-or-nothing write as the overloads above.
    public func save(_ catalog: Catalog, _ mcp: MCPConfiguration, _ docs: DocsConfiguration) throws {
        try requireUnchanged([(catalog.storedVersion, [catalogURL]), (mcp.storedVersion, [mcpURL]), (docs.storedVersion, [docsURL])])
        try snapshotLibrary()
        try writeTogether([(try encoder.encode(catalog), catalogURL), (try encoder.encode(mcp), mcpURL), (try encoder.encode(docs), docsURL)])
    }

    /// Renaming a tag reaches all four: skills, projects' choices, servers and documents.
    public func save(_ catalog: Catalog, _ config: LocalConfiguration, _ mcp: MCPConfiguration, _ docs: DocsConfiguration) throws {
        try requireUnchanged([(catalog.storedVersion, [catalogURL]), (config.storedVersion, localFiles), (mcp.storedVersion, [mcpURL]), (docs.storedVersion, [docsURL])])
        try snapshotLibrary()
        try writeTogether([(try encoder.encode(catalog), catalogURL)] + (try localWrites(config)) + [(try encoder.encode(mcp), mcpURL), (try encoder.encode(docs), docsURL)])
    }

    private func writeTogether(_ writes: [(data: Data, url: URL)]) throws {
        let rollback = try FileRollback(files: writes.map(\.url))
        try rollback.perform {
            for write in writes {
                try Self.writeData(write.data, to: write.url)
            }
        }
    }
    public func secrets() throws -> [String: String] { try read(secretsURL, fallback: [:]) }
    /// Test seam for libraries written before 0.18.0; nothing in the app writes this file any more.
    func replaceSecrets(_ values: [String: String]) throws { try writeSecrets(values) }
    private func writeSecrets(_ values: [String: String]) throws {
        try Self.writeData(encoder.encode(values), to: secretsURL)
    }

    public func snapshots() throws -> [LibrarySnapshot] {
        guard fm.fileExists(atPath: snapshotsDirectory.path) else { return [] }
        return try fm.contentsOfDirectory(at: snapshotsDirectory, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles])
            .compactMap { directory in
                var isDirectory: ObjCBool = false
                guard fm.fileExists(atPath: directory.path, isDirectory: &isDirectory), isDirectory.boolValue else { return nil }
                let files = ((try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [])
                    .map(\.lastPathComponent).filter { ["catalog.json", "projects.local.json", "selections.json", "mcp.json", "docs.json"].contains($0) }.sorted()
                guard !files.isEmpty else { return nil }
                let date = (try? directory.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return LibrarySnapshot(name: directory.lastPathComponent, date: date, files: files)
            }
            .sorted { $0.date > $1.date }
    }

    @discardableResult
    public func restoreSnapshot(named name: String) throws -> [String] {
        guard name == URL(fileURLWithPath: name).lastPathComponent, !name.contains("..") else { throw SkillboxError.unsafePath(name) }
        let directory = snapshotsDirectory.appending(path: name).standardizedFileURL
        guard Self.isDirectChild(directory, of: snapshotsDirectory) else { throw SkillboxError.unsafePath(directory.path) }
        let targets = ["catalog.json": catalogURL, "projects.local.json": localURL, "selections.json": selectionsURL, "mcp.json": mcpURL, "docs.json": docsURL]
        var replacements: [URL: Data] = [:]
        for (filename, target) in targets {
            let source = directory.appending(path: filename)
            guard fm.fileExists(atPath: source.path) else { continue }
            let data = try Data(contentsOf: source)
            switch filename {
            case "catalog.json": _ = try decoder.decode(Catalog.self, from: data)
            case "projects.local.json": _ = try decoder.decode(LocalConfiguration.self, from: data)
            case "selections.json": _ = try decoder.decode(SelectionsConfiguration.self, from: data)
            case "mcp.json": _ = try decoder.decode(MCPConfiguration.self, from: data)
            case "docs.json": _ = try decoder.decode(DocsConfiguration.self, from: data)
            default: break
            }
            replacements[target] = data
        }
        guard !replacements.isEmpty else { throw SkillboxError.invalidInput("snapshot nie zawiera danych do przywrócenia") }
        // Written in a fixed order. Dictionary order is arbitrary, so a restore that failed halfway
        // used to leave a different set of files behind on every run — impossible to reason about
        // from a bug report, and impossible to test.
        let ordered = replacements.sorted { $0.key.lastPathComponent < $1.key.lastPathComponent }
        // Same reason as in `restoreFullBackup`: a snapshot older than `selections.json` records its
        // assignments in the files it restores, and today's `selections.json` would outrank them.
        let dropSelections = replacements[selectionsURL] == nil && replacements[localURL] != nil && fm.fileExists(atPath: selectionsURL.path)
        try snapshotLibrary()
        let rollback = try FileRollback(files: ordered.map(\.key) + (dropSelections ? [selectionsURL] : []))
        try rollback.perform {
            for (url, data) in ordered { try Self.writeData(data, to: url) }
            if dropSelections { try fm.removeItem(at: selectionsURL) }
        }
        return replacements.keys.map(\.lastPathComponent).sorted()
    }

    public func fullBackups() throws -> [FullBackupInfo] {
        let directory = root.appending(path: "backups/full")
        guard fm.fileExists(atPath: directory.path) else { return [] }
        return try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]).map { item in
            do {
                let metadata = try decoder.decode(FullBackupMetadata.self, from: Data(contentsOf: item.appending(path: "backup.json")))
                return FullBackupInfo(name: item.lastPathComponent, createdAt: metadata.createdAt, applicationVersion: metadata.applicationVersion, label: metadata.label)
            } catch {
                // A backup that cannot be read is still listed, with the reason: hiding it would make
                // a part of the recovery story disappear without a word.
                let date = (try? item.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return FullBackupInfo(name: item.lastPathComponent, createdAt: date, applicationVersion: "?", problem: error.localizedDescription)
            }
        }.sorted { $0.createdAt > $1.createdAt }
    }

    /// A named backup is one the user asked for before something risky, so the daily automatic ones
    /// never push it out: named and unnamed backups are pruned separately.
    @discardableResult public func createFullBackup(applicationVersion: String, label: String? = nil) throws -> FullBackupInfo {
        let label = label?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let label {
            // It becomes part of the folder name.
            guard label.count <= 60, label.range(of: "^[\\p{L}\\p{N}][\\p{L}\\p{N} ._-]*$", options: .regularExpression) != nil else {
                throw SkillboxError.invalidInput("nazwa backupu może mieć do 60 znaków: litery, cyfry, spacje, kropki, podkreślenia i myślniki")
            }
        }
        let formatter = ISO8601DateFormatter(); formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let name = formatter.string(from: .now).replacingOccurrences(of: ":", with: "-") + "-" + UUID().uuidString.prefix(8)
            + (label.map { "-" + $0.replacingOccurrences(of: " ", with: "-") } ?? "")
        let directory = root.appending(path: "backups/full")
        let target = directory.appending(path: name)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.appending(path: "backups").path)
        let stage = directory.appending(path: ".\(name).tmp-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: stage) }
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: stage.path)
        try atomicWrite(try catalog(), to: stage.appending(path: "catalog.json"))
        // Both halves come from the same, already migrated read. Writing the raw `selections.json`
        // next to a re-encoded `projects.local.json` meant a backup of a pre-0.17 library saved the
        // projects *without* their old attachment fields and *without* the recovered selections —
        // so restoring it produced exactly the empty library the migration exists to prevent.
        let configuration = try configuration()
        var selections = SelectionsConfiguration()
        selections.selections = configuration.selections
        try atomicWrite(configuration, to: stage.appending(path: "projects.local.json"))
        try atomicWrite(selections, to: stage.appending(path: "selections.json"))
        try atomicWrite(try mcpConfiguration(), to: stage.appending(path: "mcp.json"))
        // Since 0.18.0 a local value — including a token — lives in `mcp.json` itself, so its copy
        // in a backup carries the same weight as the legacy secrets file next to it.
        try Self.restrictIfSensitive(stage.appending(path: "mcp.json"), fm: fm)
        try atomicWrite(try docsConfiguration(), to: stage.appending(path: "docs.json"))
        // New MCP entries keep all local values directly in mcp.json. Preserve a legacy secrets
        // file only when it actually still has values, so fresh backups do not create an empty,
        // misleading mcp-secrets.json.
        let legacySecrets = try secrets()
        if !legacySecrets.isEmpty {
            try atomicWrite(legacySecrets, to: stage.appending(path: "mcp-secrets.json"))
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: stage.appending(path: "mcp-secrets.json").path)
        }
        try atomicWrite(FullBackupMetadata(applicationVersion: applicationVersion, label: label), to: stage.appending(path: "backup.json"))
        if fm.fileExists(atPath: skillsDirectory.path) { try fm.copyItem(at: skillsDirectory, to: stage.appending(path: "skills")) } else { try fm.createDirectory(at: stage.appending(path: "skills"), withIntermediateDirectories: true) }
        try fm.moveItem(at: stage, to: target)
        // Manual backups used to accumulate forever — the only cleanup was the user remembering to
        // delete old ones by hand. Now that a daily one is created automatically, an unbounded list
        // would just grow silently; capped the same way snapshots are, so a day of skill updates —
        // one backup each — cannot push out everything older than that day.
        let named = Set(try fullBackups().filter { $0.label != nil }.map(\.name))
        try prune(directory, keeping: 14, days: 7) { !named.contains($0.lastPathComponent) }
        try prune(directory, keeping: 14, days: 7) { named.contains($0.lastPathComponent) }
        return FullBackupInfo(name: name, createdAt: .now, applicationVersion: applicationVersion, label: label)
    }

    public func restoreFullBackup(named name: String) throws {
        guard name == URL(fileURLWithPath: name).lastPathComponent, !name.contains("..") else { throw SkillboxError.unsafePath(name) }
        let package = root.appending(path: "backups/full/\(name)").standardizedFileURL
        guard Self.isDirectChild(package, of: root.appending(path: "backups/full")) else { throw SkillboxError.unsafePath(name) }
        let metadata = try decoder.decode(FullBackupMetadata.self, from: Data(contentsOf: package.appending(path: "backup.json")))
        guard metadata.formatVersion == 1 else { throw SkillboxError.invalidInput("nieobsługiwana wersja pełnego backupu") }
        _ = try decoder.decode(Catalog.self, from: Data(contentsOf: package.appending(path: "catalog.json")))
        _ = try decoder.decode(LocalConfiguration.self, from: Data(contentsOf: package.appending(path: "projects.local.json")))
        _ = try decoder.decode(MCPConfiguration.self, from: Data(contentsOf: package.appending(path: "mcp.json")))
        let legacySecretsURL = package.appending(path: "mcp-secrets.json")
        let backupHasLegacySecrets = fm.fileExists(atPath: legacySecretsURL.path)
        if backupHasLegacySecrets {
            _ = try decoder.decode([String: String].self, from: Data(contentsOf: legacySecretsURL))
        }
        // Backups made before documents, or before selections moved into their own file, lack those
        // names — that is not corruption, just an older backup, so each is validated only when
        // present instead of failing the whole restore.
        if fm.fileExists(atPath: package.appending(path: "docs.json").path) {
            _ = try decoder.decode(DocsConfiguration.self, from: Data(contentsOf: package.appending(path: "docs.json")))
        }
        if fm.fileExists(atPath: package.appending(path: "selections.json").path) {
            _ = try decoder.decode(SelectionsConfiguration.self, from: Data(contentsOf: package.appending(path: "selections.json")))
        }
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: package.appending(path: "skills").path, isDirectory: &isDirectory), isDirectory.boolValue else { throw SkillboxError.invalidInput("backup nie zawiera katalogu skills") }
        let rollbackRoot = root.appending(path: "backups/restore-rollbacks")
        let rollback = rollbackRoot.appending(path: UUID().uuidString)
        try fm.createDirectory(at: rollback, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.appending(path: "backups").path)
        let names = ["catalog.json", "projects.local.json", "selections.json", "mcp.json", "mcp-secrets.json", "docs.json", "skills"]
        for name in names {
            let current = root.appending(path: name), copy = rollback.appending(path: name)
            if fm.fileExists(atPath: current.path) {
                try fm.copyItem(at: current, to: copy)
                try Self.restrictIfSensitive(copy, fm: fm)
            }
        }
        do {
            for name in names {
                let target = root.appending(path: name); let backupItem = package.appending(path: name)
                // "docs.json" and "selections.json" are the names that can legitimately be missing
                // from an older backup.
                guard fm.fileExists(atPath: backupItem.path) else {
                    // A backup older than `selections.json` keeps its assignments in the files just
                    // restored. Today's `selections.json` left in place would win the migration
                    // over them, and the restore would report success while keeping the current
                    // assignments.
                    if name == "selections.json", fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
                    continue
                }
                if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
                try fm.copyItem(at: backupItem, to: target)
            }
            if !backupHasLegacySecrets, fm.fileExists(atPath: secretsURL.path) { try fm.removeItem(at: secretsURL) }
            // Restored copies carry the permissions the backup had, which for a backup taken before
            // 0.24.1 means the defaults. The protection is re-applied from the current rule instead
            // of being inherited from the archive.
            for name in ["mcp.json", "mcp-secrets.json"] { try Self.restrictIfSensitive(root.appending(path: name), fm: fm) }
        } catch {
            var report = RollbackReport()
            for name in names {
                let target = root.appending(path: name), saved = rollback.appending(path: name)
                report.attempt(name) {
                    if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
                    if fm.fileExists(atPath: saved.path) { try fm.copyItem(at: saved, to: target); try Self.restrictIfSensitive(target, fm: fm) }
                }
            }
            // `restore-rollbacks/` is pruned to three entries, so this copy survives long enough to
            // be useful — and the message says where it is.
            throw report.error(after: error, keeping: report.succeeded ? nil : rollback.path)
        }
        try pruneFullRestoreBackups(at: rollbackRoot, keeping: 3)
    }

    public func deleteFullBackup(named name: String) throws {
        guard name == URL(fileURLWithPath: name).lastPathComponent, !name.contains("..") else { throw SkillboxError.unsafePath(name) }
        let target = root.appending(path: "backups/full/\(name)").standardizedFileURL
        guard Self.isDirectChild(target, of: root.appending(path: "backups/full")) else { throw SkillboxError.unsafePath(name) }
        try fm.removeItem(at: target)
    }

    /// Checked after symlinks are resolved, not by spelling: an entry that is a link to somewhere
    /// else is a direct child by name only, and restoring from it would read data from outside.
    static func isDirectChild(_ item: URL, of parent: URL) -> Bool {
        item.resolvingSymlinksInPath().deletingLastPathComponent() == parent.standardizedFileURL.resolvingSymlinksInPath()
            && item.standardizedFileURL.deletingLastPathComponent() == parent.standardizedFileURL
    }

    private func pruneFullRestoreBackups(at directory: URL, keeping limit: Int) throws {
        let items = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])
        let sorted = items.sorted { ((try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) > ((try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
        for item in sorted.dropFirst(limit) { try fm.removeItem(at: item) }
    }

    private func read<T: Decodable>(_ url: URL, fallback: T) throws -> T {
        guard fm.fileExists(atPath: url.path) else { return fallback }
        return try decoder.decode(T.self, from: Data(contentsOf: url))
    }

    private func atomicWrite<T: Encodable>(_ value: T, to url: URL) throws {
        try Self.writeData(encoder.encode(value), to: url)
    }

    private static let sensitiveFiles = ["mcp.json", "mcp-secrets.json"]

    /// Sensitive data is private from the first byte, including when recovery creates a lost file.
    /// `restricted` overrides the name rule for files outside the library that can hold a secret too,
    /// like a project's generated MCP configuration.
    static func writeData(_ data: Data, to url: URL, restricted: Bool? = nil) throws {
        let fm = FileManager.default
        guard restricted ?? sensitiveFiles.contains(url.lastPathComponent) else {
            try data.write(to: url, options: .atomic)
            return
        }
        let temporary = url.deletingLastPathComponent().appending(path: ".agentbox-\(UUID().uuidString).tmp")
        defer { try? fm.removeItem(at: temporary) }
        guard fm.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600]),
              rename(temporary.path, url.path) == 0 else {
            throw SkillboxError.commandFailed("nie można zapisać \(url.lastPathComponent)")
        }
    }

    /// Files that can hold a value the user typed as a secret are readable only by their owner.
    ///
    /// Since 0.18.0 an imported token is stored as a literal value in `mcp.json` rather than in the
    /// separate secrets file, which quietly moved secret material into a file created with default
    /// permissions — and into every snapshot copy of it.
    static func restrictIfSensitive(_ url: URL, fm: FileManager) throws {
        guard sensitiveFiles.contains(url.lastPathComponent), fm.fileExists(atPath: url.path) else { return }
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    /// A snapshot outside a save, for operations that change the library behind the store's back
    /// (`agentbox git pull`).
    public func takeSnapshot() throws { try snapshotLibrary() }

    private func snapshotLibrary() throws {
        // `selections.json` belongs here as much as the rest: since attachments moved out of
        // `projects.local.json` it is the only file saying which skills, servers, documents and
        // plugins a project uses. Leaving it out made every restore a silent half-restore — the
        // catalog came back while the assignments stayed as the mistake had left them.
        let sources = [catalogURL, localURL, selectionsURL, mcpURL, docsURL].filter { fm.fileExists(atPath: $0.path) }
        guard !sources.isEmpty else { return }
        let formatter = ISO8601DateFormatter(); formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let name = formatter.string(from: .now).replacingOccurrences(of: ":", with: "-") + "-" + UUID().uuidString
        let snapshot = snapshotsDirectory.appending(path: name)
        try fm.createDirectory(at: snapshot, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: snapshotsDirectory.path)
        for source in sources {
            let copy = snapshot.appending(path: source.lastPathComponent)
            try fm.copyItem(at: source, to: copy)
            // A snapshot of `mcp.json` is a copy of whatever secrets it holds.
            try Self.restrictIfSensitive(copy, fm: fm)
        }
        try prune(snapshotsDirectory, keeping: 10, days: 7)
    }

    /// Keeps the `limit` newest entries plus the newest one of each of the last `days` days. Ten
    /// slots alone meant a burst of small edits — tags one by one — pushed out yesterday's state.
    /// Used for snapshots and full backups; hidden files (`.DS_Store`) are not entries.
    private func prune(_ directory: URL, keeping limit: Int, days: Int, where included: (URL) -> Bool = { _ in true }) throws {
        guard fm.fileExists(atPath: directory.path) else { return }
        let items = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]).filter(included)
        let dated = items.map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
            .sorted { $0.1 > $1.1 }
        var kept = Set(dated.prefix(limit).map(\.0))
        let calendar = Calendar.current
        let oldest = calendar.date(byAdding: .day, value: -(days - 1), to: calendar.startOfDay(for: .now)) ?? .distantPast
        var daysSeen = Set<Date>()
        for (item, date) in dated where date >= oldest && daysSeen.insert(calendar.startOfDay(for: date)).inserted { kept.insert(item) }
        for (item, _) in dated where !kept.contains(item) { try fm.removeItem(at: item) }
    }
}
