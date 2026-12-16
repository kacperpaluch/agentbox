import CryptoKit
import Foundation

/// A command Claude Code or Codex runs at one point of a session — before a tool call, when a turn
/// stops. Both clients read the same shape (event → matcher group → command handlers), so one
/// definition is written to each client's own file unchanged.
public struct HookDefinition: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    /// The library name, also the key of the record of what Agentbox wrote.
    public var name: String
    public var event: String
    /// Empty matches everything; events without a matcher ignore it.
    public var matcher: String
    public var command: String
    /// Seconds; `nil` keeps the client's default.
    public var timeout: Int?
    public var tools: [Tool]

    public init(id: UUID = UUID(), name: String, event: String, matcher: String = "", command: String, timeout: Int? = nil, tools: [Tool] = HookDefinition.clients) {
        self.id = id; self.name = name; self.event = event; self.matcher = matcher
        self.command = command; self.timeout = timeout; self.tools = tools
    }

    /// OpenCode and Vibe take hooks as code or not at all, so only these two get them.
    public static let clients: [Tool] = [.claude, .codex]

    // shortcut: both lists are copied from the clients' documentation (12.2026); a client that adds
    // an event needs it added here. They are strict because an unknown event can make Codex drop
    // the whole hooks file and Claude Code report its settings as invalid.
    public static let claudeEvents = [
        "SessionStart", "Setup", "UserPromptSubmit", "UserPromptExpansion", "PreSkillShellCommand", "PreToolUse",
        "PermissionRequest", "PermissionDenied", "PostToolUse", "PostToolUseFailure", "PostToolBatch", "Notification",
        "MessageDisplay", "SubagentStart", "SubagentStop", "TaskCreated", "TaskCompleted", "Stop", "StopFailure",
        "TeammateIdle", "InstructionsLoaded", "ConfigChange", "CwdChanged", "DirectoryAdded", "FileChanged",
        "WorktreeCreate", "WorktreeRemove", "PreCompact", "PostCompact", "PreModelSwitch", "PostModelSwitch",
        "Elicitation", "ElicitationResult", "SessionEnd"
    ]
    public static let codexEvents = [
        "SessionStart", "UserPromptSubmit", "PreToolUse", "PermissionRequest", "PostToolUse", "PreCompact", "PostCompact",
        "SubagentStart", "SubagentStop", "Stop", "Interrupt", "PreModelRequest", "PostModelRequest", "SessionEnd"
    ]
    /// The window's event list: the ones both clients know first, in session order, then the rest.
    public static var knownEvents: [String] {
        let shared = claudeEvents.filter(codexEvents.contains)
        let rest = Set(claudeEvents + codexEvents).subtracting(shared).sorted()
        return shared + rest
    }

    public static func supports(_ tool: Tool, event: String) -> Bool {
        switch tool {
        case .claude: claudeEvents.contains(event)
        case .codex: codexEvents.contains(event)
        case .opencode, .vibe: false
        }
    }

    /// The matcher group as both clients store it.
    var group: [String: Any] {
        var handler: [String: Any] = ["type": "command", "command": command]
        if let timeout { handler["timeout"] = timeout }
        var group: [String: Any] = ["hooks": [handler]]
        if !matcher.isEmpty { group["matcher"] = matcher }
        return group
    }
}

/// One client file a synchronization would write hooks into.
public struct HookPreview: Sendable {
    public var tool: Tool
    public var file: String
    /// The whole new file. Empty means it should not exist: nothing is left in it.
    public var content: String
    public var added: [String]
    public var updated: [String]
    public var removed: [String]
    /// Hooks Agentbox wrote and someone changed since, which this write would replace.
    public var edited: [String]
    /// Whether applying would change the file or the record of what Agentbox wrote.
    public var changed: Bool
    let manifest: URL
    let entries: [String: ManagedHook]
}

/// What Agentbox wrote for one hook: enough to find its group again and to tell an edit from a
/// removal. `command` is how an edited group is still recognised.
struct ManagedHook: Codable, Equatable, Sendable {
    var event: String
    var digest: String
    var command: String
}

struct HookTarget {
    var tool: Tool
    var file: URL
    var manifest: URL
}

enum HookRenderer {
    /// Claude Code keeps `.claude/settings.local.json` out of Git on its own and reads hooks from it
    /// like from any settings file, so a project's hooks never land in the team's shared settings.
    static func projectTargets(_ project: URL, tools: [Tool]) -> [HookTarget] {
        let manifest = projectManifest(project)
        return HookDefinition.clients.filter(tools.contains).map { tool in
            HookTarget(tool: tool, file: project.appending(path: tool == .claude ? ".claude/settings.local.json" : ".codex/hooks.json"), manifest: manifest)
        }
    }

    static func globalTargets(home: URL, tools: [Tool]) -> [HookTarget] {
        HookDefinition.clients.filter(tools.contains).map { tool in
            let folder = home.appending(path: tool == .claude ? ".claude" : ".codex")
            return HookTarget(tool: tool, file: folder.appending(path: tool == .claude ? "settings.json" : "hooks.json"),
                              manifest: folder.appending(path: ".skillbox/hooks-manifest.json"))
        }
    }

    static func projectManifest(_ project: URL) -> URL { project.appending(path: ".skillbox/hooks-manifest.json") }

    /// Clients the project's record still lists hooks for.
    static func managedTools(_ project: URL) throws -> Set<Tool> {
        Set(try manifest(projectManifest(project)).filter { !$0.value.isEmpty }.keys.compactMap(Tool.init(rawValue:)))
    }

    /// Previews for the targets that have hooks now or had them before; the others are not read.
    static func previews(_ targets: [HookTarget], hooks: [HookDefinition]) throws -> [HookPreview] {
        try targets.compactMap { target in
            let desired = hooks.filter { $0.tools.contains(target.tool) }.sorted { $0.name < $1.name }
            let recorded = try manifest(target.manifest)[target.tool.rawValue] ?? [:]
            guard !desired.isEmpty || !recorded.isEmpty else { return nil }
            return try preview(target, hooks: desired, recorded: recorded)
        }
    }

    /// Replaces the groups Agentbox wrote, in place, and leaves every other key and group as it is.
    /// A group is Agentbox's when it is byte for byte what was recorded; one that still runs the
    /// recorded command is the same hook edited by hand, and one gone entirely was removed by hand.
    static func preview(_ target: HookTarget, hooks: [HookDefinition], recorded: [String: ManagedHook]) throws -> HookPreview {
        let path = target.file.path
        let raw = try SkillboxService.existingText(at: target.file)
        var root: [String: Any] = [:]
        if !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let object = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any] else {
                throw SkillboxError.invalidInput("\(path) nie jest poprawnym obiektem JSON — Agentbox nie zapisze w nim hooków")
            }
            root = object
        }
        let original = root
        var events: [String: [Any]] = [:]
        if let value = root["hooks"] {
            guard let object = value as? [String: Any] else { throw SkillboxError.invalidInput("klucz hooks w \(path) nie jest obiektem") }
            for (event, list) in object {
                guard let groups = list as? [Any] else { throw SkillboxError.invalidInput("hooks.\(event) w \(path) nie jest listą") }
                events[event] = groups
            }
        }
        let desired = Dictionary(uniqueKeysWithValues: hooks.map { ($0.name, $0) })
        var edited: [String] = [], placed = Set<String>()
        for (name, entry) in recorded.sorted(by: { $0.key < $1.key }) {
            var groups = events[entry.event] ?? []
            let wanted = desired[name].flatMap { $0.event == entry.event ? $0 : nil }
            var index = groups.firstIndex { digest($0) == entry.digest }
            if index == nil, let wanted { index = groups.firstIndex { digest($0) == digest(wanted.group) } }
            if index == nil, let found = groups.firstIndex(where: { commands(in: $0).contains(entry.command) }) {
                index = found; edited.append(name)
            }
            guard let index else { continue }
            if let wanted { groups[index] = wanted.group; placed.insert(name) } else { groups.remove(at: index) }
            events[entry.event] = groups
        }
        for hook in hooks where !placed.contains(hook.name) {
            var groups = events[hook.event] ?? []
            // The same group written by hand is taken over instead of doubled.
            if !groups.contains(where: { digest($0) == digest(hook.group) }) { groups.append(hook.group) }
            events[hook.event] = groups
        }
        let kept = events.filter { !$0.value.isEmpty }
        if kept.isEmpty { root.removeValue(forKey: "hooks") } else { root["hooks"] = kept }
        let content: String
        if NSDictionary(dictionary: root).isEqual(to: original) { content = raw }
        else if root.isEmpty { content = "" }
        else { content = String(decoding: try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]), as: UTF8.self) + "\n" }
        let entries = Dictionary(uniqueKeysWithValues: hooks.map { ($0.name, ManagedHook(event: $0.event, digest: digest($0.group), command: $0.command)) })
        return HookPreview(
            tool: target.tool, file: path, content: content,
            added: hooks.map(\.name).filter { recorded[$0] == nil },
            updated: hooks.map(\.name).filter { recorded[$0] != nil && recorded[$0] != entries[$0] },
            removed: recorded.keys.filter { desired[$0] == nil }.sorted(),
            edited: edited.sorted(), changed: content != raw || entries != recorded,
            manifest: target.manifest, entries: entries)
    }

    /// Writes every changed file and record together; a failure puts all of them back. The previous
    /// version of each file goes to `history`, as for the MCP files, once the whole write succeeded.
    static func apply(_ previews: [HookPreview], history: URL?) throws {
        let pending = previews.filter(\.changed)
        guard !pending.isEmpty else { return }
        let fm = FileManager.default
        let files = pending.map { URL(fileURLWithPath: $0.file) }
        var manifests: [URL] = []
        for preview in pending where !manifests.contains(preview.manifest) { manifests.append(preview.manifest) }
        let previous = try files.map { fm.fileExists(atPath: $0.path) ? try Data(contentsOf: $0) : nil }
        let rollback = try FileRollback(files: files + manifests)
        try rollback.perform {
            for (preview, file) in zip(pending, files) {
                try SkillboxService.injectedFailure?("hooks:\(preview.tool.rawValue)")
                if preview.content.isEmpty {
                    if fm.fileExists(atPath: file.path) { try fm.removeItem(at: file) }
                } else if (try? String(contentsOf: file, encoding: .utf8)) != preview.content {
                    try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try SkillboxStore.writeData(Data(preview.content.utf8), to: file)
                }
            }
            for url in manifests {
                var state = try manifest(url)
                for preview in pending where preview.manifest == url { state[preview.tool.rawValue] = preview.entries.isEmpty ? nil : preview.entries }
                if state.isEmpty {
                    if fm.fileExists(atPath: url.path) { try fm.removeItem(at: url) }
                    SkillboxService.removeIfEmpty(url.deletingLastPathComponent())
                } else {
                    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                    try SkillboxStore.writeData(try encoder.encode(state), to: url)
                }
            }
        }
        guard let history else { return }
        for (file, data) in zip(files, previous) {
            guard let data else { continue }
            let copy = SkillboxService.scratchDirectory().appending(path: file.lastPathComponent)
            // The write already succeeded; a history that cannot be kept must not report it as failed.
            try? fm.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: copy)
            try? MCPHistory.record(previous: copy, of: file, in: history)
            try? fm.removeItem(at: copy.deletingLastPathComponent())
        }
    }

    static func manifest(_ url: URL) throws -> [String: [String: ManagedHook]] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        do { return try JSONDecoder().decode([String: [String: ManagedHook]].self, from: Data(contentsOf: url)) } catch {
            throw SkillboxError.invalidInput("\(url.path) jest uszkodzony — Agentbox nie wie, które hooki zapisał")
        }
    }

    static func digest(_ group: Any) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: group, options: [.sortedKeys, .fragmentsAllowed]) else { return "" }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func commands(in group: Any) -> [String] {
        ((group as? [String: Any])?["hooks"] as? [[String: Any]])?.compactMap { $0["command"] as? String } ?? []
    }
}

extension SkillboxService {
    public func libraryHooks() async throws -> [HookDefinition] {
        (try await store.catalog().hooks ?? []).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Adds a hook or corrects one in place. The identity stays, so every place that chose it
    /// follows the correction at its next synchronization.
    @discardableResult
    public func saveHook(_ hook: HookDefinition) async throws -> HookDefinition {
        var catalog = try await store.catalog()
        var values = catalog.hooks ?? []
        let stored = try Self.validated(hook, among: values.filter { $0.id != hook.id })
        if let index = values.firstIndex(where: { $0.id == hook.id }) { values[index] = stored } else { values.append(stored) }
        catalog.hooks = values
        try await store.save(catalog)
        return stored
    }

    /// Removes the hooks and every choice of them in one write. Their groups leave the client files
    /// at the next synchronization of each place, through the record of what Agentbox wrote there.
    public func deleteHooks(ids: [UUID]) async throws {
        let removed = Set(ids)
        var catalog = try await store.catalog()
        var values = catalog.hooks ?? []
        if let missing = removed.first(where: { id in !values.contains { $0.id == id } }) { throw SkillboxError.invalidInput("hooka nie ma w bibliotece: \(missing)") }
        values.removeAll { removed.contains($0.id) }
        catalog.hooks = values
        var config = try await store.configuration()
        for key in config.selections.keys {
            guard let chosen = config.selections[key]?.hookIDs, chosen.contains(where: removed.contains) else { continue }
            config.selections[key]?.hookIDs = chosen.filter { !removed.contains($0) }
        }
        try await store.save(catalog, config)
    }

    static func validated(_ hook: HookDefinition, among others: [HookDefinition]) throws -> HookDefinition {
        var stored = hook
        stored.name = hook.name.trimmingCharacters(in: .whitespacesAndNewlines)
        stored.event = hook.event.trimmingCharacters(in: .whitespacesAndNewlines)
        stored.matcher = hook.matcher.trimmingCharacters(in: .whitespacesAndNewlines)
        stored.command = hook.command.trimmingCharacters(in: .whitespacesAndNewlines)
        stored.tools = Tool.allCases.filter(hook.tools.contains)
        guard stored.name.range(of: "^[a-zA-Z0-9_-]+$", options: .regularExpression) != nil else {
            throw SkillboxError.invalidInput("nazwa hooka może zawierać litery, cyfry, _ i -")
        }
        guard !others.contains(where: { $0.name.caseInsensitiveCompare(stored.name) == .orderedSame }) else {
            throw SkillboxError.invalidInput("hook o nazwie \(stored.name) już jest w bibliotece")
        }
        guard !stored.command.isEmpty else { throw SkillboxError.invalidInput("podaj komendę hooka") }
        guard !stored.tools.isEmpty, stored.tools.allSatisfy(HookDefinition.clients.contains) else {
            throw SkillboxError.invalidInput("hooki obsługują Claude Code i Codex — wybierz co najmniej jednego z nich")
        }
        for tool in stored.tools where !HookDefinition.supports(tool, event: stored.event) {
            throw SkillboxError.invalidInput("\(tool == .claude ? "Claude Code" : "Codex") nie zna zdarzenia „\(stored.event)” — wybierz inne albo odznacz tego klienta")
        }
        if let timeout = stored.timeout, timeout <= 0 { throw SkillboxError.invalidInput("limit czasu hooka musi być dodatni") }
        return stored
    }

    func assignedHooks(_ selection: AttachmentSelection) async throws -> [HookDefinition] {
        let ids = selection.hookIDs ?? []
        return (try await store.catalog().hooks ?? []).filter { ids.contains($0.id) }
    }

    /// The hook files of one project as the next synchronization would leave them.
    public func previewHooks(projectID: UUID) async throws -> [HookPreview] {
        let config = try await store.configuration()
        guard let project = config.resolvedProjects.first(where: { $0.id == projectID }) else { throw SkillboxError.projectNotFound(projectID.uuidString) }
        let hooks = try await assignedHooks(config.storedSelection(for: .project(projectID)))
        return try HookRenderer.previews(HookRenderer.projectTargets(URL(fileURLWithPath: project.path), tools: project.tools), hooks: hooks)
    }
}
