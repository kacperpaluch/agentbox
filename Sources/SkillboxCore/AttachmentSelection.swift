import Foundation

/// Everything that can be attached to one place: which clients it is for, and which skills, MCP
/// servers and documents land there.
///
/// Agentbox has two kinds of place — a project and the user's own machine ("globalnie"). Each used
/// to carry its attachments in a different shape: skills inline on `Project`, servers and documents
/// in side maps in `mcp.json`/`docs.json`, and the global choice as loose fields on
/// `LocalConfiguration`.
///
/// Now there is one type and one file: `selections.json`, keyed by project id or `"global"` (a
/// library from before 0.47.0 also holds parent-folder keys, which nothing reads any more).
/// `Project` keeps these fields as properties, because the whole sync path reads them, but they are
/// filled in by `LocalConfiguration.resolved(_:)` — never stored on the project itself.
public struct AttachmentSelection: Codable, Hashable, Sendable {
    /// Which clients this place is configured for. Lives here rather than on the place itself
    /// because the global target has nowhere else to put it.
    public var tools: [Tool]
    public var skillIDs: [String]
    public var serverIDs: [UUID]
    public var docIDs: [String]
    /// Optional so existing selections decode without migration.
    public var claudePluginIDs: [UUID]?
    /// Optional so selections written before 0.60.0 decode without migration.
    public var hookIDs: [UUID]?
    /// Read from a library written before 0.48.0 and expanded by `SkillboxStore.directSelection`.
    var legacyTags = LegacyTagSelection()

    public init(tools: [Tool] = [], skillIDs: [String] = [], serverIDs: [UUID] = [], docIDs: [String] = [], claudePluginIDs: [UUID]? = nil, hookIDs: [UUID]? = nil) {
        self.tools = tools; self.skillIDs = skillIDs
        self.serverIDs = serverIDs; self.docIDs = docIDs
        self.claudePluginIDs = claudePluginIDs; self.hookIDs = hookIDs
    }

    enum CodingKeys: String, CodingKey { case tools, skillIDs, serverIDs, docIDs, claudePluginIDs, hookIDs }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        tools = try values.decode([Tool].self, forKey: .tools)
        skillIDs = try values.decode([String].self, forKey: .skillIDs)
        serverIDs = try values.decode([UUID].self, forKey: .serverIDs)
        docIDs = try values.decode([String].self, forKey: .docIDs)
        claudePluginIDs = try values.decodeIfPresent([UUID].self, forKey: .claudePluginIDs)
        hookIDs = try values.decodeIfPresent([UUID].self, forKey: .hookIDs)
        legacyTags = try LegacyTagSelection(from: decoder)
    }

    /// The old keys are still written, empty after the migration: a version up to 0.50.0 cannot
    /// decode a selection without them, and a present empty list is what tells
    /// `withLegacyAttachments` that older data elsewhere must not fill the field.
    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(tools, forKey: .tools)
        try values.encode(skillIDs, forKey: .skillIDs)
        try values.encode(serverIDs, forKey: .serverIDs)
        try values.encode(docIDs, forKey: .docIDs)
        try values.encodeIfPresent(claudePluginIDs, forKey: .claudePluginIDs)
        try values.encodeIfPresent(hookIDs, forKey: .hookIDs)
        try legacyTags.encode(to: encoder)
    }

    public var isEmpty: Bool {
        skillIDs.isEmpty && serverIDs.isEmpty && docIDs.isEmpty && (claudePluginIDs?.isEmpty ?? true) && (hookIDs?.isEmpty ?? true)
    }
}

/// How a selection assigned items by tag up to 0.47.x. Only the migration reads it.
struct LegacyTagSelection: Codable, Hashable, Sendable {
    var skillTags: [String] = []
    /// Skills dropped from the place even though a selected tag matched them.
    var excludedSkillIDs: [String] = []
    var serverTags: [String] = []
    var docTags: [String] = []
    var isEmpty: Bool { self == LegacyTagSelection() }

    init() {}
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        skillTags = try values.decodeIfPresent([String].self, forKey: .skillTags) ?? []
        excludedSkillIDs = try values.decodeIfPresent([String].self, forKey: .excludedSkillIDs) ?? []
        serverTags = try values.decodeIfPresent([String].self, forKey: .serverTags) ?? []
        docTags = try values.decodeIfPresent([String].self, forKey: .docTags) ?? []
    }
}

/// A place attachments can land. `project` carries the id it is stored under; `global` needs none,
/// because there is exactly one per Mac. A parent folder is a group, not a place: it has no record.
public enum SelectionTarget: Hashable, Sendable {
    case project(UUID)
    case global
}

extension SelectionTarget {
    /// The key this place's attachments are stored under in `selections.json`. Projects use their
    /// UUID and the Mac itself uses a reserved name.
    public var storageKey: String {
        switch self {
        case .project(let id): return id.uuidString
        case .global: return "global"
        }
    }
}

extension LocalConfiguration {
    /// What is written down for this exact place, with no inheritance applied.
    public func storedSelection(for target: SelectionTarget) -> AttachmentSelection {
        selections[target.storageKey] ?? AttachmentSelection()
    }
}

extension SkillboxService {
    /// What this place uses. Since 0.47.0 there is no inheritance to apply — the answer is the
    /// project's own record.
    public func selection(for target: SelectionTarget) async throws -> AttachmentSelection {
        try await store.configuration().storedSelection(for: target)
    }

    /// The pure form, taking the configuration instead of reading it. The GUI already keeps it in
    /// memory and answers this question on every redraw, so it calls this rather than hitting the
    /// store — and by sharing the body it cannot drift from what a sync would do.
    public static func selection(for target: SelectionTarget, config: LocalConfiguration) -> AttachmentSelection {
        config.storedSelection(for: target)
    }

    /// Writes a selection back. One file, one save, one recovery snapshot — where this used to reach
    /// into three.
    public func setSelection(_ selection: AttachmentSelection, for target: SelectionTarget) async throws {
        var config = try await store.configuration()
        config.selections[target.storageKey] = Self.pruned(selection)
        try await store.save(config)
    }

    /// What an edit changes in a project's choice. A replaced kind (`skillIDs`, …) overwrites the
    /// project's list; `added…` and `removed…` touch only the named items and keep everything else
    /// the project had. A kind left `nil` and empty stays as it is.
    ///
    /// A bulk edit is built from these and never from a whole selection: the projects in it differ,
    /// and writing one of their choices to the others replaced what each of them had of its own.
    public struct SelectionPatch: Sendable, Equatable {
        public var skillIDs: [String]?
        public var serverIDs: [UUID]?
        public var docIDs: [String]?
        public var claudePluginIDs: [UUID]?
        public var hookIDs: [UUID]?
        public var addedSkillIDs: [String] = []
        public var removedSkillIDs: [String] = []
        public var addedServerIDs: [UUID] = []
        public var removedServerIDs: [UUID] = []
        public var addedClaudePluginIDs: [UUID] = []
        public var removedClaudePluginIDs: [UUID] = []
        public var addedHookIDs: [UUID] = []
        public var removedHookIDs: [UUID] = []

        public init(skillIDs: [String]? = nil, serverIDs: [UUID]? = nil, docIDs: [String]? = nil, claudePluginIDs: [UUID]? = nil, hookIDs: [UUID]? = nil) {
            self.skillIDs = skillIDs; self.serverIDs = serverIDs
            self.docIDs = docIDs; self.claudePluginIDs = claudePluginIDs; self.hookIDs = hookIDs
        }

        /// The window's bulk edit: the form starts from `commonSelection` of the projects, so what
        /// the user ticked or unticked against that start is the whole change. The document is
        /// replaced only when the user picked a different one.
        public init(from start: AttachmentSelection, to edited: AttachmentSelection) {
            addedSkillIDs = Array(Set(edited.skillIDs).subtracting(start.skillIDs)).sorted()
            removedSkillIDs = Array(Set(start.skillIDs).subtracting(edited.skillIDs)).sorted()
            addedServerIDs = Array(Set(edited.serverIDs).subtracting(start.serverIDs)).sorted { $0.uuidString < $1.uuidString }
            removedServerIDs = Array(Set(start.serverIDs).subtracting(edited.serverIDs)).sorted { $0.uuidString < $1.uuidString }
            let startPlugins = start.claudePluginIDs ?? [], editedPlugins = edited.claudePluginIDs ?? []
            addedClaudePluginIDs = editedPlugins.filter { !startPlugins.contains($0) }
            removedClaudePluginIDs = startPlugins.filter { !editedPlugins.contains($0) }
            let startHooks = start.hookIDs ?? [], editedHooks = edited.hookIDs ?? []
            addedHookIDs = editedHooks.filter { !startHooks.contains($0) }
            removedHookIDs = startHooks.filter { !editedHooks.contains($0) }
            if Set(edited.docIDs) != Set(start.docIDs) { docIDs = edited.docIDs }
        }

        public var isEmpty: Bool { self == SelectionPatch() }

        public func applied(to selection: AttachmentSelection) -> AttachmentSelection {
            var result = selection
            if let skillIDs { result.skillIDs = skillIDs }
            if !addedSkillIDs.isEmpty || !removedSkillIDs.isEmpty {
                result.skillIDs = Array(Set(result.skillIDs).union(addedSkillIDs).subtracting(removedSkillIDs))
            }
            if let serverIDs { result.serverIDs = serverIDs }
            if !addedServerIDs.isEmpty || !removedServerIDs.isEmpty {
                result.serverIDs = Array(Set(result.serverIDs).union(addedServerIDs).subtracting(removedServerIDs))
            }
            if let docIDs { result.docIDs = docIDs }
            if let claudePluginIDs { result.claudePluginIDs = claudePluginIDs }
            if !addedClaudePluginIDs.isEmpty || !removedClaudePluginIDs.isEmpty {
                let current = result.claudePluginIDs ?? []
                result.claudePluginIDs = current.filter { !removedClaudePluginIDs.contains($0) }
                    + addedClaudePluginIDs.filter { !current.contains($0) && !removedClaudePluginIDs.contains($0) }
            }
            if let hookIDs { result.hookIDs = hookIDs }
            if !addedHookIDs.isEmpty || !removedHookIDs.isEmpty {
                let current = result.hookIDs ?? []
                result.hookIDs = current.filter { !removedHookIDs.contains($0) }
                    + addedHookIDs.filter { !current.contains($0) && !removedHookIDs.contains($0) }
            }
            return result
        }
    }

    /// What every one of `selections` has — where a bulk edit starts, so a box is ticked only when
    /// it is ticked in each project. A document counts only when all of them use the same one.
    public static func commonSelection(_ selections: [AttachmentSelection]) -> AttachmentSelection {
        guard let first = selections.first else { return AttachmentSelection() }
        var common = AttachmentSelection(tools: first.tools)
        common.skillIDs = first.skillIDs.filter { id in selections.allSatisfy { $0.skillIDs.contains(id) } }
        common.serverIDs = first.serverIDs.filter { id in selections.allSatisfy { $0.serverIDs.contains(id) } }
        common.docIDs = selections.allSatisfy({ Set($0.docIDs) == Set(first.docIDs) }) ? first.docIDs : []
        let plugins = (first.claudePluginIDs ?? []).filter { id in selections.allSatisfy { ($0.claudePluginIDs ?? []).contains(id) } }
        common.claudePluginIDs = plugins.isEmpty ? nil : plugins
        let hooks = (first.hookIDs ?? []).filter { id in selections.allSatisfy { ($0.hookIDs ?? []).contains(id) } }
        common.hookIDs = hooks.isEmpty ? nil : hooks
        return common
    }

    /// One edit of one place's choice: only what it changes is written, so a choice changed
    /// elsewhere meanwhile — the CLI, another window — keeps what this edit does not name.
    public func updateSelection(_ patch: SelectionPatch, for target: SelectionTarget, manageGitignore: Bool? = nil) async throws {
        if case .project(let id) = target { return try await updateSelections(patch, forProjects: [id], manageGitignore: manageGitignore) }
        var config = try await store.configuration()
        config.selections[target.storageKey] = Self.pruned(patch.applied(to: config.storedSelection(for: target)))
        try await store.save(config)
    }

    /// Applies one change to several projects in one save and one snapshot, so a bulk change cannot
    /// leave half the projects updated. Each project keeps whatever the patch does not name.
    public func updateSelections(_ patch: SelectionPatch, forProjects ids: [UUID], manageGitignore: Bool? = nil) async throws {
        guard !ids.isEmpty else { return }
        var config = try await store.configuration()
        let known = Set(config.projects.map(\.id))
        if let missing = ids.first(where: { !known.contains($0) }) {
            throw SkillboxError.projectNotFound(missing.uuidString)
        }
        let targets = Set(ids)
        for id in ids {
            config.selections[id.uuidString] = Self.pruned(patch.applied(to: config.storedSelection(for: .project(id))))
        }
        if let manageGitignore {
            for index in config.projects.indices where targets.contains(config.projects[index].id) {
                config.projects[index].manageGitignore = manageGitignore
            }
        }
        try await store.save(config)
    }

    /// The shape every selection is saved in. Since 0.48.0 a selection is a plain list of ids: tags
    /// no longer assign anything, and the legacy fields are cleared here so a library written by the
    /// migration never grows them back.
    static func pruned(_ selection: AttachmentSelection) -> AttachmentSelection {
        var pruned = selection
        pruned.tools = selection.tools.sorted { $0.rawValue < $1.rawValue }
        pruned.legacyTags = LegacyTagSelection()
        pruned.skillIDs = Array(Set(selection.skillIDs)).sorted()
        pruned.serverIDs = Array(Set(selection.serverIDs)).sorted { $0.uuidString < $1.uuidString }
        pruned.docIDs = Array(Set(selection.docIDs)).sorted()
        return pruned
    }
}

extension SkillboxService {
    /// Clients this Mac uses; every synchronization skips the others. See `LocalConfiguration.enabledTools`.
    public func enabledTools() async throws -> [Tool] {
        try await store.configuration().activeTools
    }

    /// Switching a client off stops every synchronization from touching its files and leaves the
    /// files themselves in place; `cleanDisabledTools` is the separate step that removes them.
    public func setEnabledTools(_ tools: [Tool]) async throws {
        guard !tools.isEmpty else { throw SkillboxError.commandFailed("wybierz co najmniej jedno narzędzie") }
        var config = try await store.configuration()
        let enabled = Tool.allCases.filter(tools.contains)
        // Every client on is the same as no setting, so a library that never used it stays unchanged.
        config.enabledTools = enabled == Tool.allCases ? nil : enabled
        try await store.save(config)
    }

    /// Every place's attachments in one read. The GUI keeps this in memory and answers "what is
    /// attached here" from it on every redraw, instead of hitting the store per row.
    public func allSelections() async throws -> [String: AttachmentSelection] {
        try await store.configuration().selections
    }
}
