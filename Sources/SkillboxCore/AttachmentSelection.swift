import Foundation

/// Everything that can be attached to one place: which clients it is for, and which skills, MCP
/// servers and documents land there.
///
/// Agentbox has three kinds of place — a project, a parent folder whose projects inherit its
/// settings, and the user's own machine ("globalnie") — and each used to carry its attachments in a
/// different shape: skills inline on `Project`/`ProjectRoot`, servers and documents in side maps in
/// `mcp.json`/`docs.json`, and the global choice as three loose fields on `LocalConfiguration`.
/// Reading "what is attached here" meant knowing which of the three applied, and every editor in the
/// app repeated the same six-field dance.
///
/// Now there is one type and one file: `selections.json`, keyed by project id, folder id or
/// `"global"`. `Project` and `ProjectRoot` keep these fields as properties, because the whole sync
/// path reads them, but they are filled in by `LocalConfiguration.resolved(_:)` — never stored on
/// the project itself.
public struct AttachmentSelection: Codable, Hashable, Sendable {
    /// Which clients this place is configured for. Lives here rather than on the place itself
    /// because the global target has nowhere else to put it.
    public var tools: [Tool]
    public var skillIDs: [String]
    public var skillTags: [String]
    /// Skills dropped from this place even though a selected tag matches them.
    public var excludedSkillIDs: [String]
    public var serverIDs: [UUID]
    public var serverTags: [String]
    public var docIDs: [String]
    public var docTags: [String]
    /// Optional so existing selections decode without migration.
    public var claudePluginIDs: [UUID]?

    public init(
        tools: [Tool] = [],
        skillIDs: [String] = [],
        skillTags: [String] = [],
        excludedSkillIDs: [String] = [],
        serverIDs: [UUID] = [],
        serverTags: [String] = [],
        docIDs: [String] = [],
        docTags: [String] = [],
        claudePluginIDs: [UUID]? = nil
    ) {
        self.tools = tools
        self.skillIDs = skillIDs; self.skillTags = skillTags; self.excludedSkillIDs = excludedSkillIDs
        self.serverIDs = serverIDs; self.serverTags = serverTags
        self.docIDs = docIDs; self.docTags = docTags
        self.claudePluginIDs = claudePluginIDs
    }

    public var isEmpty: Bool {
        skillIDs.isEmpty && skillTags.isEmpty && serverIDs.isEmpty && serverTags.isEmpty
            && docIDs.isEmpty && docTags.isEmpty
            && (claudePluginIDs?.isEmpty ?? true)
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

    /// The same edit for several projects at once — one save and one recovery snapshot, so a bulk
    /// change cannot leave half the projects updated.
    public func setSelection(_ selection: AttachmentSelection, forProjects ids: [UUID], manageGitignore: Bool? = nil) async throws {
        guard !ids.isEmpty else { return }
        var config = try await store.configuration()
        let known = Set(config.projects.map(\.id))
        if let missing = ids.first(where: { !known.contains($0) }) {
            throw SkillboxError.projectNotFound(missing.uuidString)
        }
        let pruned = Self.pruned(selection)
        let targets = Set(ids)
        for id in ids { config.selections[id.uuidString] = pruned }
        if let manageGitignore {
            for index in config.projects.indices where targets.contains(config.projects[index].id) {
                config.projects[index].manageGitignore = manageGitignore
            }
        }
        try await store.save(config)
    }

    /// Only the named attachment fields to replace in a bulk CLI edit; `nil` leaves a project's
    /// existing choice for that kind untouched.
    public struct SelectionPatch: Sendable {
        public var skillIDs: [String]?
        public var serverIDs: [UUID]?
        public var docIDs: [String]?
        public var claudePluginIDs: [UUID]?
        public init(skillIDs: [String]? = nil, serverIDs: [UUID]? = nil, docIDs: [String]? = nil, claudePluginIDs: [UUID]? = nil) {
            self.skillIDs = skillIDs; self.serverIDs = serverIDs
            self.docIDs = docIDs; self.claudePluginIDs = claudePluginIDs
        }
    }

    /// Applies a partial selection change to several projects in one save and one snapshot, keeping
    /// each project's own choices for any kind the patch leaves `nil`.
    public func updateSelections(_ patch: SelectionPatch, forProjects ids: [UUID], manageGitignore: Bool? = nil) async throws {
        guard !ids.isEmpty else { return }
        var config = try await store.configuration()
        let known = Set(config.projects.map(\.id))
        if let missing = ids.first(where: { !known.contains($0) }) {
            throw SkillboxError.projectNotFound(missing.uuidString)
        }
        let targets = Set(ids)
        for id in ids {
            var selection = config.storedSelection(for: .project(id))
            if let skillIDs = patch.skillIDs { selection.skillIDs = skillIDs }
            if let serverIDs = patch.serverIDs { selection.serverIDs = serverIDs }
            if let docIDs = patch.docIDs { selection.docIDs = docIDs }
            if let claudePluginIDs = patch.claudePluginIDs { selection.claudePluginIDs = claudePluginIDs }
            config.selections[id.uuidString] = Self.pruned(selection)
        }
        if let manageGitignore {
            for index in config.projects.indices where targets.contains(config.projects[index].id) {
                config.projects[index].manageGitignore = manageGitignore
            }
        }
        try await store.save(config)
    }

    /// A selected tag already covers everything carrying it, so the redundant individual picks are
    /// dropped on save — otherwise removing the tag later would silently leave them behind.
    ///
    /// Since 0.48.0 a selection is a plain list of ids: tags no longer assign anything, and the
    /// legacy fields are cleared here so a library written by the migration never grows them back.
    static func pruned(_ selection: AttachmentSelection) -> AttachmentSelection {
        var pruned = selection
        pruned.tools = selection.tools.sorted { $0.rawValue < $1.rawValue }
        pruned.skillTags = []
        pruned.serverTags = []
        pruned.docTags = []
        pruned.excludedSkillIDs = []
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

    /// Switching a client off leaves its files and every selection that names it untouched;
    /// synchronization just stops writing or removing anything for it.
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
