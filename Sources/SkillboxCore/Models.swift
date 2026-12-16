import Foundation

public enum Tool: String, Codable, CaseIterable, Sendable {
    case claude, codex, opencode, vibe

    /// Codex, OpenCode and Vibe all read the shared `.agents/skills`; only Claude Code has its own
    /// folder. A project therefore holds two copies of a skill instead of one per client.
    public var projectSkillsPath: String {
        switch self {
        case .claude: ".claude/skills"
        case .codex, .opencode, .vibe: ".agents/skills"
        }
    }

    /// Where this client's copies were written up to 0.50.0. Synchronization removes what the
    /// manifest there lists; anything else in the folder is the user's and stays.
    var legacyProjectSkillsPath: String? {
        switch self {
        case .claude: nil
        case .codex: ".codex/skills"
        case .opencode: ".opencode/skills"
        case .vibe: ".vibe/skills"
        }
    }

    public func globalSkillsURL(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        switch self {
        case .claude: home.appending(path: ".claude/skills")
        case .codex: home.appending(path: ".codex/skills")
        case .opencode: home.appending(path: ".config/opencode/skills")
        // shortcut: ignores VIBE_HOME, like `.codex` ignores CODEX_HOME; honour both if anyone sets them.
        case .vibe: home.appending(path: ".vibe/skills")
        }
    }

    /// The instructions file each client reads in every session, whatever the project. Claude Code
    /// reads only `CLAUDE.md` at user level, so the document goes there. Same shortcut as `globalSkillsURL` for CODEX_HOME/VIBE_HOME.
    public func globalDocURL(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        switch self {
        case .claude: home.appending(path: ".claude/CLAUDE.md")
        case .codex: home.appending(path: ".codex/AGENTS.md")
        case .opencode: home.appending(path: ".config/opencode/AGENTS.md")
        case .vibe: home.appending(path: ".vibe/AGENTS.md")
        }
    }
}

public struct SkillSource: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case local, git }
    public var kind: Kind
    public var location: String
    public var subpath: String?
    public var branch: String?
    public var revision: String?

    public init(kind: Kind, location: String, subpath: String? = nil, branch: String? = nil, revision: String? = nil) {
        self.kind = kind; self.location = location; self.subpath = subpath
        self.branch = branch; self.revision = revision
    }

    /// `owner/repo` of a Git source — `anthropics/skills` rather than just `skills`, which several
    /// authors use. Works for `https://host/owner/repo(.git)` and `git@host:owner/repo`; `nil` for a
    /// local skill.
    public var repositoryName: String? {
        guard kind == .git else { return nil }
        let path = location.range(of: "://").map { String(location[$0.upperBound...]) } ?? location
        var parts = path.split(whereSeparator: { $0 == "/" || $0 == ":" }).map(String.init)
        if let last = parts.last, last.hasSuffix(".git") { parts[parts.count - 1] = String(last.dropLast(4)) }
        return parts.suffix(2).joined(separator: "/")
    }
}

public struct Skill: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var tags: [String]
    public var source: SkillSource
    public var updatedAt: Date

    public init(id: String, name: String, tags: [String] = [], source: SkillSource, updatedAt: Date = .now) {
        self.id = id; self.name = name; self.tags = tags
        self.source = source; self.updatedAt = updatedAt
    }
}

public struct Project: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var path: String
    // Filled in from `selections.json` by `resolved(_:)`; see `CodingKeys` below. Defaults let the
    // synthesized decoder work without them being present in the file.
    public var tools: [Tool] = []
    public var skillIDs: [String] = []
    /// Whether Agentbox may add generated MCP files to the project's tracked `.gitignore`.
    /// `nil` means no, so existing projects are never modified without an explicit choice.
    public var manageGitignore: Bool?
    /// Parent folder this project came from. `nil` for a project added on its own, so projects
    /// saved before parent folders existed keep decoding and keep their own settings.
    public var rootID: UUID?
    /// Used before 0.47.0 to say whether a project used its own settings or followed the folder.
    /// Inheritance is gone: every project owns its selection and new records write `true`. The field
    /// stays so a library from 0.45.x still reads, and so 0.45.x reads a migrated library correctly.
    public var overridesRoot: Bool?

    public init(id: UUID = UUID(), name: String, path: String, tools: [Tool] = [], skillIDs: [String] = [], manageGitignore: Bool? = nil, rootID: UUID? = nil, overridesRoot: Bool? = nil) {
        self.id = id; self.name = name; self.path = path; self.tools = tools
        self.skillIDs = skillIDs; self.manageGitignore = manageGitignore
        self.rootID = rootID; self.overridesRoot = overridesRoot
    }

    /// What a project *is* — identity, where it lives, whether it follows a folder — is all that
    /// `projects.local.json` holds. What is *attached* to it lives in `selections.json`, under one
    /// key, together with every other place's attachments.
    ///
    /// `tools` and `skillIDs` stay as properties because the whole sync path reads them, but they
    /// are filled in by `LocalConfiguration.resolved(_:)` from the selection — never decoded from or written to this file.
    enum CodingKeys: String, CodingKey { case id, name, path, manageGitignore, rootID, overridesRoot }
}

/// A parent folder added with `Dodaj wiele`. Since 0.47.0 it is a group in the projects list and a
/// place to watch for new subfolders — it owns no attachments. Every project has its own selection,
/// and a change made to several projects is a bulk edit, not inheritance.
public struct ProjectRoot: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var path: String
    /// Read from a library written before 0.47.0, when a folder could set `.gitignore` for the
    /// projects that followed it. The migration copies it onto those projects; nothing writes it.
    public var manageGitignore: Bool?
    /// Whether Agentbox looks for new subfolders here and offers to add them as projects.
    public var watchesNewFolders: Bool
    /// Subfolders the user dismissed. They are never offered again until the list is cleared.
    public var ignoredPaths: [String]

    public init(id: UUID = UUID(), name: String, path: String, manageGitignore: Bool? = nil, watchesNewFolders: Bool = true, ignoredPaths: [String] = []) {
        self.id = id; self.name = name; self.path = path
        self.manageGitignore = manageGitignore
        self.watchesNewFolders = watchesNewFolders; self.ignoredPaths = ignoredPaths
    }

    /// The folder's identity and watch settings live here. Attachments used to live in
    /// `selections.json` under the folder's id; new versions never write them.
    enum CodingKeys: String, CodingKey { case id, name, path, manageGitignore, watchesNewFolders, ignoredPaths }
}

/// A subfolder of a watched parent folder that is not a project yet and was not dismissed.
public struct DetectedProjectFolder: Codable, Identifiable, Hashable, Sendable {
    public var rootID: UUID
    public var rootName: String
    public var path: String
    public var id: String { path }
    public var name: String { URL(fileURLWithPath: path).lastPathComponent }

    public init(rootID: UUID, rootName: String, path: String) {
        self.rootID = rootID; self.rootName = rootName; self.path = path
    }
}

/// A shared text synchronized into a project as `AGENTS.md`, which every client reads — Claude
/// Code included — so a project's `CLAUDE.md` is never written.
public struct AgentDoc: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var tags: [String]
    public var content: String
    public var updatedAt: Date

    public init(id: String, name: String, tags: [String] = [], content: String, updatedAt: Date = .now) {
        self.id = id; self.name = name; self.tags = tags
        self.content = content; self.updatedAt = updatedAt
    }
}

/// The bytes on disk a stored value was read from. Never written to a file.
///
/// The service reads a value, changes a copy and saves it back, with other work in between — and
/// another operation, or `agentbox` running next to the app, can save the same file meanwhile. An
/// atomic write only keeps the file whole; it does not stop the later save from wiping out the
/// earlier one. Each value therefore remembers what it was read from, and the store refuses to
/// save it over anything else. A value built from scratch carries no version and is not checked.
public struct StoredVersion: Sendable {
    var digest: String?
    public init() {}
    init(digest: String) { self.digest = digest }
}

public struct DocsConfiguration: Codable, Sendable {
    public var version = 1
    public var docs: [AgentDoc] = []
    public var storedVersion = StoredVersion()
    public init() {}
    enum CodingKeys: String, CodingKey { case version, docs }
}

public struct Catalog: Codable, Sendable {
    public var version = 1
    public var skills: [Skill] = []
    /// Optional for libraries created before 0.19.0.
    public var claudePlugins: [ClaudePluginDefinition]?
    /// The skill folders each source repository held at the last import or update, so a check can
    /// tell which ones are new. Optional for libraries written before 0.55.0.
    public var upstream: [UpstreamRecord]?
    /// Optional for libraries written before 0.60.0.
    public var hooks: [HookDefinition]?
    public var storedVersion = StoredVersion()
    public init() {}
    enum CodingKeys: String, CodingKey { case version, skills, claudePlugins, upstream, hooks }
}

public struct UpstreamRecord: Codable, Hashable, Sendable {
    public var location: String
    public var branch: String?
    /// Folders relative to the repository, `.` for its root.
    public var known: [String]
}

public struct ClaudePluginDefinition: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var marketplace: String
    public var plugin: String
    public var scope: ClaudePluginScope
    public init(id: UUID = UUID(), name: String, marketplace: String, plugin: String, scope: ClaudePluginScope = .project) {
        self.id = id; self.name = name; self.marketplace = marketplace; self.plugin = plugin; self.scope = scope
    }
}

public struct LocalConfiguration: Codable, Sendable {
    public var projects: [Project] = []
    /// Parent folders added in a batch. What their projects inherit lives in `selections`.
    public var projectRoots: [ProjectRoot]?
    /// Starting attachments for a newly created project. This is local to the Mac, just like the
    /// project list: it is a convenience template, not an assignment that existing projects inherit.
    public var projectDefaults = AttachmentSelection(tools: Tool.allCases)
    /// Clients this Mac uses. `nil` means all of them, which is what every library saved before
    /// this setting existed gets. A client left out here is skipped by every synchronization while
    /// the projects keep it in their selection, so switching it back on needs no re-editing.
    public var enabledTools: [Tool]?
    public var activeTools: [Tool] { enabledTools.map { enabled in Tool.allCases.filter(enabled.contains) } ?? Tool.allCases }
    /// Every place's attachments, keyed by project id, folder id or `"global"`. Read from and
    /// written to `selections.json` by the store — never part of `projects.local.json`, which is
    /// this Mac's local record.
    public var selections: [String: AttachmentSelection] = [:]
    /// Covers `projects.local.json` and `selections.json` together, since they are saved together.
    public var storedVersion = StoredVersion()
    public init() {}

    // `backupRemote` used to live here, pointing at the library's Git backup. That feature is gone,
    // so the key is simply no longer decoded; an older `projects.local.json` still carrying it reads
    // fine and drops it on the next save.
    enum CodingKeys: String, CodingKey { case projects, projectRoots, projectDefaults, enabledTools }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        projects = try values.decodeIfPresent([Project].self, forKey: .projects) ?? []
        projectRoots = try values.decodeIfPresent([ProjectRoot].self, forKey: .projectRoots)
        // MVP libraries have no template yet. They retain the historical new-project starting point:
        // all supported clients selected, with no attached content.
        projectDefaults = try values.decodeIfPresent(AttachmentSelection.self, forKey: .projectDefaults)
            ?? AttachmentSelection(tools: Tool.allCases)
        enabledTools = try values.decodeIfPresent([Tool].self, forKey: .enabledTools)
    }
}

/// `selections.json`. One file answering "what is attached where", for projects, parent folders and
/// this Mac alike.
///
/// Unlike `projects.local.json` it holds nothing about this Mac: the keys are bare UUIDs and the
/// values name skills, servers and documents that all live in the library anyway — no paths, no
/// project names. Snapshots and full backups copy it, so a restore brings back which skills a
/// project used.
public struct SelectionsConfiguration: Codable, Sendable {
    public var version = 1
    public var selections: [String: AttachmentSelection] = [:]
    public init() {}
}

public struct FullBackupMetadata: Codable, Sendable {
    public var formatVersion: Int
    public var createdAt: Date
    public var applicationVersion: String
    /// What the user called this backup; `nil` for automatic ones and those made before 0.51.0.
    public var label: String?
    public init(formatVersion: Int = 1, createdAt: Date = .now, applicationVersion: String, label: String? = nil) { self.formatVersion = formatVersion; self.createdAt = createdAt; self.applicationVersion = applicationVersion; self.label = label }
}

public struct FullBackupInfo: Identifiable, Hashable, Sendable {
    public var id: String { name }
    public var name: String
    public var createdAt: Date
    public var applicationVersion: String
    /// Why the backup cannot be read; `nil` for a backup that can be restored.
    public var problem: String?
    public var label: String?
    public init(name: String, createdAt: Date, applicationVersion: String, problem: String? = nil, label: String? = nil) { self.name = name; self.createdAt = createdAt; self.applicationVersion = applicationVersion; self.problem = problem; self.label = label }
}

public struct SyncResult: Sendable {
    public var copied: [String] = []
    public var removed: [String] = []
    public init() {}
}

/// `sse` is the older remote transport Claude Code still names separately. OpenCode and Codex have
/// one remote kind, so for them it renders exactly like `http`.
public enum MCPTransport: String, Codable, CaseIterable, Sendable { case stdio, http, sse }

public struct MCPServer: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var transport: MCPTransport
    public var command: String
    public var arguments: [String]
    public var url: String
    /// Maps environment variable passed to the server -> source environment variable name.
    public var environment: [String: String]
    /// Maps HTTP header -> source environment variable name. Literal secrets are intentionally unsupported.
    public var headers: [String: String]
    public var enabled: Bool
    public var literalEnvironment: [String: String]?
    public var literalHeaders: [String: String]?
    public var secretEnvironment: [String: String]?
    public var secretHeaders: [String: String]?
    public var tags: [String]?

    public init(id: UUID = UUID(), name: String, transport: MCPTransport, command: String = "", arguments: [String] = [], url: String = "",
                environment: [String: String] = [:], headers: [String: String] = [:], enabled: Bool = true,
                literalEnvironment: [String: String]? = nil, literalHeaders: [String: String]? = nil,
                secretEnvironment: [String: String]? = nil, secretHeaders: [String: String]? = nil, tags: [String]? = nil) {
        self.id = id; self.name = name; self.transport = transport; self.command = command
        self.arguments = arguments; self.url = url; self.environment = environment
        self.headers = headers; self.enabled = enabled
        self.literalEnvironment = literalEnvironment; self.literalHeaders = literalHeaders
        self.secretEnvironment = secretEnvironment; self.secretHeaders = secretHeaders
        self.tags = tags
    }

    /// Keeps a full connection definition while deliberately creating a new library identity.
    /// Project assignments use `id`, so they never follow a duplicated server automatically.
    public func duplicated(name: String) -> MCPServer {
        var copy = self
        copy.id = UUID()
        copy.name = name
        return copy
    }
}

public struct MCPConfiguration: Codable, Sendable {
    public var version = 1
    public var servers: [MCPServer] = []
    /// Removed in 0.46.0 together with `Serwery klientów`. The fields stay only so a library written
    /// by an older version still decodes; the store clears them on read and nothing writes them.
    public var projectDisabledGlobalServers: [String: [String: [String]]]?
    public var defaultDisabledGlobalServers: [String: [String]]?
    public var storedVersion = StoredVersion()
    public init() {}
    enum CodingKeys: String, CodingKey { case version, servers, projectDisabledGlobalServers, defaultDisabledGlobalServers }
}

public struct MCPImportSummary: Sendable {
    public var servers: [MCPServer]
    public var stdioCount: Int
    public var httpCount: Int
    public var fields: [MCPImportField]
    /// True when the pasted JSON is one server definition rather than a map of named servers.
    public var isSingleServerInput: Bool
    public init(servers: [MCPServer], stdioCount: Int, httpCount: Int, fields: [MCPImportField] = [], isSingleServerInput: Bool = false) { self.servers = servers; self.stdioCount = stdioCount; self.httpCount = httpCount; self.fields = fields; self.isSingleServerInput = isSingleServerInput }
}

/// How one MCP value is written down: as a reference to a system environment variable, or as the
/// value itself. This is a display type only — it is never persisted, so it carries no third
/// "secret" case any more. Older versions had one, back when values could live in a separate
/// `mcp-secrets.json`; nothing writes that file today.
public enum MCPValueClassification: String, CaseIterable, Sendable {
    case environment = "Zmienna systemowa"
    case literal = "Wartość lokalna"
}

public struct MCPImportField: Identifiable, Hashable, Sendable {
    public enum Location: String, Codable, Sendable { case environment, header }
    public var id: String
    public var serverName: String
    public var location: Location
    public var key: String
    public var displayValue: String
    public var classification: MCPValueClassification

    /// Builds the identity used to match a field with its user-chosen classification.
    /// The unit separator cannot appear in server names or sane keys, unlike "|".
    public static func fieldID(serverName: String, location: Location, key: String) -> String {
        "\(serverName)\u{1F}\(location.rawValue)\u{1F}\(key)"
    }

    public init(serverName: String, location: Location, key: String, displayValue: String, classification: MCPValueClassification) {
        self.id = Self.fieldID(serverName: serverName, location: location, key: key)
        self.serverName = serverName; self.location = location; self.key = key
        self.displayValue = displayValue; self.classification = classification
    }
}

public struct MCPManagedField: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var location: MCPImportField.Location
    public var key: String
    /// The real value — including a secret's plaintext. Agentbox is local and single-user, so the
    /// field editor shows it as is instead of masking it; only `classification` decides whether it
    /// ever leaves this Mac.
    public var value: String
    public var classification: MCPValueClassification

    public init(id: UUID = UUID(), location: MCPImportField.Location, key: String, value: String = "", classification: MCPValueClassification) {
        self.id = id; self.location = location; self.key = key; self.value = value
        self.classification = classification
    }
}

public struct MCPPreview: Sendable {
    public var tool: Tool
    public var file: String
    /// The full new content of `file`. Empty means the file should not exist at all: it is never
    /// created, and an existing one is removed when the preview is applied.
    public var content: String
    public var added: [String]
    public var removed: [String]
    /// A previously managed file that this tool no longer writes to, for example `opencode.json`
    /// after `opencode.jsonc` appeared. Its managed entries are stripped in the same transaction.
    public var staleFile: String?
    public var staleContent: String?
    /// Managed entries changed in the project since the last write, which this one would overwrite.
    public var edited: [String]
    public init(tool: Tool, file: String, content: String, added: [String], removed: [String], staleFile: String? = nil, staleContent: String? = nil, edited: [String] = []) {
        self.tool = tool; self.file = file; self.content = content; self.added = added; self.removed = removed
        self.staleFile = staleFile; self.staleContent = staleContent; self.edited = edited
    }
}

public struct SkillSyncPreview: Sendable {
    /// The first of `tools`; a user directory always belongs to exactly one client.
    public var tool: Tool
    /// Every client reading this folder.
    public var tools: [Tool]
    public var target: String
    public var added: [String]
    /// Managed skills whose library version is newer than the copy recorded in the manifest.
    /// Skills that are already up to date appear in none of these lists.
    public var updated: [String]
    public var removed: [String]
    /// Managed copies changed in this folder since they were written, which a write would replace
    /// or remove. A copy that matches the library is not listed: nothing in it can be lost.
    public var edited: [String]
    public var label: String { tools.map(\.rawValue).joined(separator: ", ") }
    public init(tool: Tool, tools: [Tool]? = nil, target: String, added: [String], updated: [String], removed: [String], edited: [String] = []) {
        self.tool = tool; self.tools = tools ?? [tool]; self.target = target
        self.added = added; self.updated = updated; self.removed = removed; self.edited = edited
    }
}

/// The plan for one client's user-level instructions file on this Mac (`Tool.globalDocURL`).
public struct GlobalDocPreview: Sendable, Hashable {
    public var tool: Tool
    public var file: String
    /// The document the file will hold, `nil` when it goes away.
    public var docID: String?
    public var added: [String]
    public var removed: [String]
    /// The file on disk differs from what synchronization would leave there.
    public var changed: Bool
    /// Same document as before, new text.
    public var updated: Bool { changed && added.isEmpty && removed.isEmpty && docID != nil }
    public init(tool: Tool, file: String, docID: String?, added: [String], removed: [String], changed: Bool) {
        self.tool = tool; self.file = file; self.docID = docID; self.added = added; self.removed = removed; self.changed = changed
    }
}

/// The plan for one generated file that is not tied to a specific `Tool` — today `AGENTS.md` and the
/// `CLAUDE.md` import that is always generated alongside it.
public struct DocPreview: Sendable {
    public var file: String
    /// The full new content of `file`. Empty means the file should not exist at all: it is never
    /// created, and an existing managed copy is removed.
    public var content: String
    public var added: [String]
    public var removed: [String]
    /// The file is nobody's business but the user's and must not be touched at all — not written,
    /// not removed. Set when Agentbox does not manage it and cannot even read it as text, where
    /// "empty content" would otherwise be indistinguishable from "delete this file".
    public var leaveAsIs: Bool
    public init(file: String, content: String, added: [String], removed: [String], leaveAsIs: Bool = false) {
        self.file = file; self.content = content; self.added = added; self.removed = removed
        self.leaveAsIs = leaveAsIs
    }
}

public struct ProjectSyncPreview: Sendable {
    public var skills: [SkillSyncPreview]
    public var mcp: [MCPPreview]
    public var docs: [DocPreview]
    public var plugins: [ClaudePluginPreview]
    public var hooks: [HookPreview]
    public init(skills: [SkillSyncPreview], mcp: [MCPPreview], docs: [DocPreview] = [], plugins: [ClaudePluginPreview] = [], hooks: [HookPreview] = []) {
        self.skills = skills; self.mcp = mcp; self.docs = docs; self.plugins = plugins; self.hooks = hooks
    }
    /// Selected plugins Claude Code has not been asked for yet. The project status counts these,
    /// so `Synchronizuj` is offered for a plugin exactly as it is for a missing skill.
    public var missingPlugins: [ClaudePluginPreview] { plugins.filter { !$0.isInstalled } }

    /// Work done in the project that synchronizing would overwrite, one line each, with the place
    /// inside the project: `.claude/skills`, `.codex/config.toml`, `.mcp.json`.
    public var edits: [String] {
        func place(_ path: String) -> String {
            let parts = path.split(separator: "/").suffix(2)
            return parts.first?.hasPrefix(".") == true ? parts.joined(separator: "/") : String(parts.last ?? "")
        }
        return skills.flatMap { item in item.edited.map { "skill \($0) (\(place(item.target)))" } }
            + mcp.flatMap { item in item.edited.map { "MCP \($0) (\(place(item.file)))" } }
            + hooks.flatMap { item in item.edited.map { "hook \($0) (\(place(item.file)))" } }
    }
    /// Why the project is not synchronized as it is, or `nil`.
    public var editsProblem: String? {
        edits.isEmpty ? nil : "Zmieniono w projekcie: \(edits.joined(separator: ", ")). Przejmij zmiany albo nadpisz je w podglądzie synchronizacji (CLI: project adopt-changes, sync project --overwrite)."
    }
}

public struct ProjectSyncPlan: Identifiable, Sendable {
    public var id: UUID { project.id }
    public var project: Project
    public var preview: ProjectSyncPreview
    /// Why this project is left out of the run; the others are synchronized without it.
    public var problem: String?

    public init(project: Project, preview: ProjectSyncPreview, problem: String? = nil) {
        self.project = project
        self.preview = preview
        self.problem = problem
    }
}

/// Whether a project's files still match the library, without opening its full preview.
public struct ProjectStatus: Identifiable, Sendable, Equatable {
    public enum State: Sendable, Equatable {
        case synced
        case pending(added: Int, outdated: Int, removed: Int)
        /// Synchronization would stop: an unmanaged skill or MCP entry blocks it.
        case blocked(String)
        /// The project folder is gone.
        case missing
    }
    public var id: UUID { projectID }
    public var projectID: UUID
    public var state: State

    public init(projectID: UUID, state: State) { self.projectID = projectID; self.state = state }
}

/// A skill directory found inside a project that Agentbox does not manage and that is not yet
/// in the library. Adopting it copies it into the library so it can be synchronized everywhere.
public struct AdoptableSkill: Identifiable, Hashable, Sendable {
    public var id: String { path }
    public var suggestedID: String
    public var path: String
    public var tool: Tool
    public init(suggestedID: String, path: String, tool: Tool) { self.suggestedID = suggestedID; self.path = path; self.tool = tool }
}

/// A candidate `addGitCollection` found a `SKILL.md` for but did not import — its id already
/// belongs to a skill from a different source, so overwriting it silently would have been wrong.
public struct SkippedSkill: Identifiable, Hashable, Sendable {
    public var id: String
    public var reason: String
    public init(id: String, reason: String) { self.id = id; self.reason = reason }
}

/// The outcome of importing a Git collection. One conflicting or invalid candidate no longer sinks
/// the whole batch — every other skill in the repository still gets imported and saved, and
/// `skipped` says which ones did not and why.
public struct GitImportResult: Sendable {
    public var imported: [Skill]
    public var skipped: [SkippedSkill]
    public init(imported: [Skill], skipped: [SkippedSkill] = []) { self.imported = imported; self.skipped = skipped }
}

/// The outcome of updating a batch of skills. A repository that cannot be reached fails only its
/// own skills, so `failed` names them instead of the whole run disappearing behind one error.
public struct SkillUpdateResult: Sendable {
    public var updated: [Skill]
    public var failed: [SkippedSkill]
    public var unchanged: [String]
    public init(updated: [Skill], failed: [SkippedSkill] = [], unchanged: [String] = []) { self.updated = updated; self.failed = failed; self.unchanged = unchanged }
}

public struct ProjectSyncOutcome: Identifiable, Sendable {
    public enum State: Sendable, Equatable {
        case synced
        /// Already matched the library, so nothing was written and no backup was taken.
        case upToDate
        /// Nothing was written: a conflict, or work in the project that would be overwritten.
        case blocked(String)
        /// The project was rolled back to its previous state; the message explains why.
        case failed(String)
        /// Not attempted, because an earlier project failed.
        case skipped
    }
    public var id: UUID { plan.project.id }
    public var plan: ProjectSyncPlan
    public var state: State

    public init(plan: ProjectSyncPlan, state: State) { self.plan = plan; self.state = state }
}

public struct LibrarySnapshot: Identifiable, Hashable, Sendable {
    public var id: String { name }
    public var name: String
    public var date: Date
    public var files: [String]
    public init(name: String, date: Date, files: [String]) { self.name = name; self.date = date; self.files = files }
}

public enum SkillboxError: LocalizedError {
    case invalidSkill(String), duplicateSkill(String), skillNotFound(String)
    case projectNotFound(String), commandFailed(String), unsafePath(String)
    case mcpConflict(String), skillConflict(String)
    case docNotFound(String), docConflict(String)
    /// Input that is not about a skill — a project name, a backup, a command-line value. The text
    /// says what is wrong on its own, so it is shown as written.
    case invalidInput(String)

    public var errorDescription: String? {
        switch self {
        case .invalidInput(let value): value.prefix(1).uppercased() + value.dropFirst()
        case .invalidSkill(let value): "Nieprawidłowy skill: \(value)"
        case .duplicateSkill(let value): "Skill już istnieje: \(value)"
        case .skillNotFound(let value): "Nie znaleziono skilla: \(value)"
        case .projectNotFound(let value): "Nie znaleziono projektu: \(value)"
        case .commandFailed(let value): "Polecenie nie powiodło się: \(value)"
        case .unsafePath(let value): "Niebezpieczna ścieżka: \(value)"
        case .mcpConflict(let value): "Konflikt MCP: \(value)"
        case .skillConflict(let value): "Konflikt skilla: \(value)"
        case .docNotFound(let value): "Nie znaleziono dokumentu: \(value)"
        case .docConflict(let value): "Konflikt dokumentu: \(value)"
        }
    }
}

/// One step of a long run reported to the UI, so "synchronizuję" can say *which* project and how
/// many are left instead of spinning anonymously.
public struct SyncProgress: Sendable, Equatable {
    public var done: Int
    public var total: Int
    /// What is happening right now, ready to show ("Synchronizuję agentbox").
    public var label: String
    public init(done: Int, total: Int, label: String) { self.done = done; self.total = total; self.label = label }
}

public typealias SyncProgressHandler = @Sendable (SyncProgress) async -> Void

/// One file a skill carries next to its `SKILL.md` — a script, a template, a reference document.
public struct SkillFile: Sendable, Equatable, Identifiable {
    /// Relative to the skill directory, e.g. `scripts/run.sh`.
    public let path: String
    public let size: Int
    public let isExecutable: Bool
    public var id: String { path }
}
