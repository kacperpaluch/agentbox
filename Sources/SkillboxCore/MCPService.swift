import CryptoKit
import Foundation

extension SkillboxService {
    public func mcpConfiguration() async throws -> MCPConfiguration { try await store.mcpConfiguration() }

    public func saveMCPServer(_ server: MCPServer) async throws {
        var config = try await store.mcpConfiguration()
        guard server.name.range(of: "^[a-zA-Z0-9_-]+$", options: .regularExpression) != nil else { throw SkillboxError.invalidInput("nazwa MCP może zawierać litery, cyfry, _ i -") }
        // Project tag assignments are stored lowercased, so server tags must be too — a server
        // tagged "SEO" was silently never matched by a project tag saved as "seo".
        var stored = server
        stored.tags = stored.tags.map(SkillboxService.normalizedTags)
        if let index = config.servers.firstIndex(where: { $0.id == stored.id }) {
            guard !config.servers.contains(where: { $0.id != stored.id && $0.name == stored.name }) else { throw SkillboxError.mcpConflict("serwer \(stored.name) już istnieje") }
            config.servers[index] = stored
        }
        else if config.servers.contains(where: { $0.name == stored.name }) { throw SkillboxError.mcpConflict("serwer \(stored.name) już istnieje") }
        else { config.servers.append(stored) }
        try await store.save(config)
    }

    /// Creates an independent, byte-for-byte MCP definition under a user-selected name.  This is
    /// deliberately separate from the editor save path: rebuilding a server from form fields can
    /// otherwise omit data that is not currently visible in that form.
    public func duplicateMCPServer(id: UUID, name: String) async throws -> MCPServer {
        var config = try await store.mcpConfiguration()
        guard let source = config.servers.first(where: { $0.id == id }) else {
            throw SkillboxError.mcpConflict("serwer MCP nie istnieje")
        }
        guard name.range(of: "^[a-zA-Z0-9_-]+$", options: .regularExpression) != nil else {
            throw SkillboxError.invalidInput("nazwa MCP może zawierać litery, cyfry, _ i -")
        }
        guard !config.servers.contains(where: { $0.name == name }) else {
            throw SkillboxError.mcpConflict("serwer \(name) już istnieje")
        }
        let copy = source.duplicated(name: name)
        config.servers.append(copy)
        try await store.save(config)
        return copy
    }

    /// Every MCP value lives in the local library configuration. `${NAME}` is the only special
    /// form: it forwards a system environment variable instead of storing a literal value.
    ///
    /// Values an older version put in `mcp-secrets.json` are listed here too, resolved to what they
    /// actually are. Without that the editor showed a legacy server with no fields at all, and
    /// saving it — which rebuilds the server from exactly these fields — dropped the reference
    /// along with the header or variable it stood for. Listing them migrates the value into
    /// `mcp.json` on the next save, which is where every value lives now.
    public func managedFields(serverID: UUID) async throws -> [MCPManagedField] {
        let config = try await store.mcpConfiguration()
        guard let server = config.servers.first(where: { $0.id == serverID }) else { throw SkillboxError.mcpConflict("serwer MCP nie istnieje") }
        return Self.managedFields(of: server, secrets: try await store.secrets())
    }

    static func managedFields(of server: MCPServer, secrets: [String: String]) -> [MCPManagedField] {
        var fields: [MCPManagedField] = []
        fields += server.environment.map { MCPManagedField(location: .environment, key: $0.key, value: "${\($0.value)}", classification: .literal) }
        fields += (server.literalEnvironment ?? [:]).map { MCPManagedField(location: .environment, key: $0.key, value: $0.value, classification: .literal) }
        fields += (server.secretEnvironment ?? [:]).map { MCPManagedField(location: .environment, key: $0.key, value: secrets[$0.value] ?? "", classification: .literal) }
        fields += server.headers.map { MCPManagedField(location: .header, key: $0.key, value: $0.key.lowercased() == "authorization" ? "Bearer ${\($0.value)}" : "${\($0.value)}", classification: .literal) }
        fields += (server.literalHeaders ?? [:]).map { MCPManagedField(location: .header, key: $0.key, value: $0.value, classification: .literal) }
        // `jsonServer` renders a legacy Authorization secret as `Bearer <token>`, so it is shown the
        // same way here — what the editor displays is what the project file will contain.
        fields += (server.secretHeaders ?? [:]).map { key, account in
            let raw = secrets[account] ?? ""
            return MCPManagedField(location: .header, key: key, value: key.lowercased() == "authorization" ? "Bearer \(raw)" : raw, classification: .literal)
        }
        return fields.sorted { $0.location.rawValue == $1.location.rawValue ? $0.key < $1.key : $0.location.rawValue < $1.location.rawValue }
    }

    public func saveMCPServer(_ server: MCPServer, managedFields fields: [MCPManagedField]) async throws {
        var config = try await store.mcpConfiguration()
        let index = config.servers.firstIndex(where: { $0.id == server.id })
        guard server.name.range(of: "^[a-zA-Z0-9_-]+$", options: .regularExpression) != nil else { throw SkillboxError.invalidInput("nazwa MCP może zawierać litery, cyfry, _ i -") }
        guard !config.servers.contains(where: { $0.id != server.id && $0.name == server.name }) else { throw SkillboxError.mcpConflict("serwer \(server.name) już istnieje") }
        let updated = try Self.applyingFields(fields, to: server)
        if let index { config.servers[index] = updated } else { config.servers.append(updated) }
        try await store.save(config)
    }

    /// The server as the form describes it: its variables and headers replaced by `fields`.
    static func applyingFields(_ fields: [MCPManagedField], to server: MCPServer) throws -> MCPServer {
        var updated = server
        updated.tags = updated.tags.map(SkillboxService.normalizedTags)
        updated.environment = [:]; updated.headers = [:]
        updated.literalEnvironment = [:]; updated.literalHeaders = [:]
        updated.secretEnvironment = nil; updated.secretHeaders = nil
        var seen = Set<String>()
        for field in fields {
            let key = field.key.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else { throw SkillboxError.mcpConflict("nazwa pola MCP nie może być pusta") }
            let identity = "\(field.location.rawValue)|\(key.lowercased())"
            guard seen.insert(identity).inserted else { throw SkillboxError.mcpConflict("pole \(key) występuje więcej niż raz") }
            let value = field.value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty else { throw SkillboxError.mcpConflict("podaj wartość dla \(key)") }
            let reference = field.location == .header ? Self.headerReference(key: key, value: value) : Self.environmentReference(value)
            if let reference {
                if field.location == .environment { updated.environment[key] = reference } else { updated.headers[key] = reference }
            } else if field.location == .environment { updated.literalEnvironment?[key] = field.value }
            else { updated.literalHeaders?[key] = field.value }
        }
        return updated
    }

    /// Adds tags to several servers at once, merging with whatever each one already has — the MCP
    /// counterpart of `addTags(skillIDs:tags:)` in the Library tab.
    public func addMCPServerTags(serverIDs: [UUID], tags: [String]) async throws {
        var config = try await store.mcpConfiguration()
        let normalized = SkillboxService.normalizedTags(tags)
        var found = Set<UUID>()
        for index in config.servers.indices where serverIDs.contains(config.servers[index].id) {
            config.servers[index].tags = Array(Set((config.servers[index].tags ?? []) + normalized)).sorted()
            found.insert(config.servers[index].id)
        }
        if let missing = serverIDs.first(where: { !found.contains($0) }) { throw SkillboxError.mcpConflict("serwer MCP nie istnieje: \(missing)") }
        try await store.save(config)
    }

    public func deleteMCPServer(id: UUID) async throws { try await deleteMCPServers(ids: [id]) }

    /// One write for a whole selection; every id is checked first, so a stale selection removes nothing.
    public func deleteMCPServers(ids: [UUID]) async throws {
        let ids = Set(ids)
        var config = try await store.mcpConfiguration()
        if let missing = ids.first(where: { id in !config.servers.contains { $0.id == id } }) { throw SkillboxError.mcpConflict("serwer MCP nie istnieje: \(missing)") }
        config.servers.removeAll { ids.contains($0.id) }
        var local = try await store.configuration()
        for key in local.selections.keys { local.selections[key]?.serverIDs.removeAll { ids.contains($0) } }
        try await store.save(local, config)
    }

    public func previewMCP(projectID: UUID) async throws -> [MCPPreview] {
        let local = try await store.configuration()
        guard let project = local.resolvedProjects.first(where: { $0.id == projectID }) else { throw SkillboxError.projectNotFound(projectID.uuidString) }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: project.path, isDirectory: &isDirectory), isDirectory.boolValue else { throw SkillboxError.projectNotFound(project.path) }
        let mcp = try await store.mcpConfiguration()
        let selection = local.storedSelection(for: .project(project.id))
        var servers = Self.assignedServers(selection: selection, mcp: mcp)
        servers.sort { $0.name < $1.name }
        let secrets = try await store.secrets()
        let projectURL = URL(fileURLWithPath: project.path)
        return try project.tools.map { tool in
            try MCPRenderer.preview(tool: tool, project: projectURL, servers: servers, secrets: secrets)
        }
    }

    /// `previews` is the preview a caller has already computed for this project. It is only ever
    /// the one from the same synchronization, so passing it changes nothing except how often the
    /// library and the project's files are read. Without one, entries changed in the project stop it.
    public func syncMCP(projectID: UUID, previews suppliedPreviews: [MCPPreview]? = nil) async throws -> [MCPPreview] {
        let previews: [MCPPreview]
        if let suppliedPreviews { previews = suppliedPreviews } else {
            previews = try await previewMCP(projectID: projectID)
            if let problem = ProjectSyncPreview(skills: [], mcp: previews).editsProblem { throw SkillboxError.invalidInput(problem) }
        }
        let local = try await store.configuration()
        guard let project = local.projects.first(where: { $0.id == projectID }) else { throw SkillboxError.projectNotFound(projectID.uuidString) }
        try MCPRenderer.apply(previews: previews, project: URL(fileURLWithPath: project.path), history: mcpHistoryDirectory)
        return previews
    }

    /// Servers a project's MCP selection names, minus anything switched off in the library.
    static func assignedServers(selection: AttachmentSelection, mcp: MCPConfiguration) -> [MCPServer] {
        let serverIDs = Set(selection.serverIDs)
        return mcp.servers.filter { serverIDs.contains($0.id) }.filter(\.enabled)
    }

    static func environmentReference(_ value: String) -> String? {
        guard value.hasPrefix("${"), value.hasSuffix("}"), value.count > 3 else { return nil }
        return String(value.dropFirst(2).dropLast())
    }

    /// A header that only forwards a system variable. The renderers write an `Authorization`
    /// reference back as `Bearer ${VAR}` and every other header as `${VAR}`, so only those exact
    /// shapes are references. `Authorization: ${TOKEN}` used to come back with a `Bearer ` it never
    /// had, and `X-Key: Bearer ${K}` lost its prefix; any other shape now stays a literal.
    static func headerReference(key: String, value: String) -> String? {
        guard key.lowercased() == "authorization" else { return environmentReference(value) }
        guard value.range(of: "Bearer ", options: [.caseInsensitive, .anchored]) != nil else { return nil }
        return environmentReference(String(value.dropFirst("Bearer ".count)))
    }
}

enum MCPRenderer {
    private static let start = "# >>> skillbox managed MCP >>>"
    private static let end = "# <<< skillbox managed MCP <<<"

    /// Every tool the project-local MCP manifest still has entries for.
    static func managedTools(_ project: URL) throws -> Set<Tool> {
        Set(try manifest(project).filter { !$0.value.isEmpty }.keys.compactMap(Tool.init(rawValue:)))
    }

    /// In the returned preview, empty `content` means the file should not exist: it is never
    /// created, and an existing one is removed. That covers a project with no MCP selection —
    /// which used to get an empty scaffold in every repository — and cleans such scaffolds up.
    static func preview(tool: Tool, project: URL, servers: [MCPServer], secrets: [String: String] = [:]) throws -> MCPPreview {
        var names = servers.map(\.name)
        var checkedServers = servers
        let previous = try manifest(project)[tool.rawValue] ?? []
        let file: URL
        let content: String
        var stale: (path: String, content: String)?
        switch tool {
        case .claude:
            file = project.appending(path: ".mcp.json")
            content = try renderedJSON(file: file, path: ["mcpServers"], servers: servers, tool: tool, previouslyManaged: Set(previous), secrets: secrets)
        case .codex:
            file = project.appending(path: ".codex/config.toml")
            content = try renderedTOML(file: file, servers: servers, previouslyManaged: Set(previous), secrets: secrets)
        case .opencode:
            let jsonc = project.appending(path: "opencode.jsonc")
            let json = project.appending(path: "opencode.json")
            file = FileManager.default.fileExists(atPath: jsonc.path) ? jsonc : json
            content = try renderedJSON(file: file, path: ["mcp"], servers: servers, tool: tool, previouslyManaged: Set(previous), secrets: secrets)
            // Adding opencode.jsonc later moves the target file. Without this, every entry
            // Agentbox had written to opencode.json would stay there forever, unmanaged.
            if file == jsonc, !previous.isEmpty, FileManager.default.fileExists(atPath: json.path) {
                let cleaned = try jsonMerged(file: json, path: ["mcp"], servers: [], tool: tool, previouslyManaged: Set(previous), secrets: secrets)
                if cleaned != (try? String(contentsOf: json, encoding: .utf8)) { stale = (json.path, cleaned) }
            }
        case .vibe:
            // Vibe is enabled for every project since 0.49.0, but it can express less than the other
            // clients: no system-variable references for stdio, one HTTP header, no SSE. A server it
            // cannot write is left out of Vibe only — blocking the whole project would stop Claude
            // and Codex too, and the old per-project Vibe switch that used to be the answer is gone.
            let supported = servers.filter(vibeSupports)
            names = supported.map(\.name)
            checkedServers = supported
            file = project.appending(path: ".vibe/config.toml")
            content = try vibeMerged(file: file, servers: supported, previouslyManaged: Set(previous), secrets: secrets)
        }
        try refuseLocalValuesInTrackedFile(file, project: project, servers: checkedServers)
        return MCPPreview(tool: tool, file: file.path, content: content,
                          added: Array(Set(names).subtracting(previous)).sorted(), removed: Array(Set(previous).subtracting(names)).sorted(),
                          staleFile: stale?.path, staleContent: stale?.content,
                          edited: try editedEntries(tool: tool, file: file, project: project, managed: previous, content: content, names: names))
    }

    /// Managed entries holding neither what Agentbox last wrote nor what it would write now — the
    /// rule `AGENTS.md` follows. An entry that is gone is not one of them: writing it again
    /// overwrites nothing. Without a recorded digest (a project last written by 0.50.0 or older)
    /// there is nothing to compare with; the next synchronization records one.
    private static func editedEntries(tool: Tool, file: URL, project: URL, managed: [String], content: String, names: [String]) throws -> [String] {
        guard let recorded = try digests(project)[tool.rawValue], FileManager.default.fileExists(atPath: file.path) else { return [] }
        let current = try entryDigests(tool: tool, text: try SkillboxService.existingText(at: file), jsonc: file.pathExtension == "jsonc", names: managed)
        let desired = try entryDigests(tool: tool, text: content, jsonc: file.pathExtension == "jsonc", names: names)
        return current.filter { entry, digest in
            guard let written = recorded[entry] else { return false }
            return digest != written && digest != desired[entry]
        }.keys.sorted()
    }

    /// One digest per managed JSON entry, whatever its formatting, or one for a TOML file's whole
    /// managed block. The digests sit next to the manifest, in the folder kept out of Git.
    private static func entryDigests(tool: Tool, text: String, jsonc: Bool, names: [String]) throws -> [String: String] {
        func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
        guard !names.isEmpty, !text.isEmpty else { return [:] }
        switch tool {
        case .codex, .vibe:
            guard let from = text.range(of: start), let to = text.range(of: end), from.lowerBound < to.upperBound else { return [:] }
            return ["blok Agentboxa": digest(Data(text[from.lowerBound..<to.upperBound].utf8))]
        case .claude, .opencode:
            let root = try JSONSerialization.jsonObject(with: Data((jsonc ? stripJSONComments(text) : text).utf8)) as? [String: Any]
            let entries = root?[tool == .claude ? "mcpServers" : "mcp"] as? [String: Any] ?? [:]
            return try entries.filter { names.contains($0.key) }.mapValues {
                digest(try JSONSerialization.data(withJSONObject: $0, options: [.sortedKeys, .fragmentsAllowed]))
            }
        }
    }

    static func digestsURL(_ project: URL) -> URL { project.appending(path: ".skillbox/mcp-digests.json") }

    private static func digests(_ project: URL) throws -> [String: [String: String]] {
        let url = digestsURL(project)
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        do { return try JSONDecoder().decode([String: [String: String]].self, from: Data(contentsOf: url)) } catch {
            throw SkillboxError.mcpConflict("\(url.path) jest uszkodzony — usuń go, a następna synchronizacja zapisze go ponownie")
        }
    }

    /// A value stored in `mcp.json` itself — typically a token — is written into the project file as
    /// is. `.git/info/exclude` keeps an untracked file out of Git, but a file the repository already
    /// tracks (`.mcp.json` is commonly shared with the team) is not protected by it at all: the next
    /// `git commit -a` would publish the token. Such a write is refused up front, in the preview, so
    /// the project shows as blocked instead of the secret landing in the working tree.
    static func refuseLocalValuesInTrackedFile(_ file: URL, project: URL, servers: [MCPServer]) throws {
        let local = servers.filter { server in
            [server.literalEnvironment, server.literalHeaders, server.secretEnvironment, server.secretHeaders].contains { !($0 ?? [:]).isEmpty }
        }
        guard !local.isEmpty, try gitRepository(containing: project) != nil else { return }
        // Relative to the project: every managed file is built as `project + name`, and an absolute
        // path spelled through `/tmp` instead of `/private/tmp` is "outside the repository" to Git.
        let relative = String(file.path.dropFirst(project.path.count + 1))
        let tracked = try ProcessRunner.run("/usr/bin/git", ["-C", project.path, "ls-files", "--", relative])
        guard !tracked.isEmpty else { return }
        throw SkillboxError.mcpConflict("\(file.lastPathComponent) jest śledzony przez Git, a serwery \(local.map(\.name).sorted().joined(separator: ", ")) mają wartości lokalne (np. tokeny), które trafiłyby do repozytorium. Zamień je na ${ZMIENNA} albo usuń plik z repozytorium (git rm --cached \(file.lastPathComponent))")
    }

    /// The full new content of one managed JSON file, or "" when it should not exist.
    ///
    /// With nothing managed now or before, an existing file is the user's alone and is returned
    /// byte for byte — re-serializing a configuration Agentbox does not own would only churn
    /// their diff. The exception is a file holding nothing beyond the empty scaffold: it is
    /// reported as removable, which also cleans up what versions before 0.9.3 left behind.
    private static func renderedJSON(file: URL, path: [String], servers: [MCPServer], tool: Tool, previouslyManaged: Set<String>, secrets: [String: String]) throws -> String {
        if servers.isEmpty, previouslyManaged.isEmpty {
            guard FileManager.default.fileExists(atPath: file.path) else { return "" }
            let raw = try String(contentsOf: file, encoding: .utf8)
            // An unparseable file is deliberately left alone here instead of throwing:
            // nothing is managed in it, so there is nothing to protect.
            let cleaned = try? jsonMerged(file: file, path: path, servers: [], tool: tool, previouslyManaged: [], secrets: [:])
            return cleaned == "" ? "" : raw
        }
        return try jsonMerged(file: file, path: path, servers: servers, tool: tool, previouslyManaged: previouslyManaged, secrets: secrets)
    }

    /// The Codex counterpart of `renderedJSON`. A stray managed block that the manifest no longer
    /// knows about is still ours by its markers, so it is stripped rather than kept forever.
    private static func renderedTOML(file: URL, servers: [MCPServer], previouslyManaged: Set<String>, secrets: [String: String]) throws -> String {
        if servers.isEmpty, previouslyManaged.isEmpty {
            guard FileManager.default.fileExists(atPath: file.path) else { return "" }
            let raw = try String(contentsOf: file, encoding: .utf8)
            let stripped = strippedManagedBlock(raw)
            if stripped.isEmpty { return "" }
            return stripped == raw ? raw : stripped + "\n"
        }
        return try codexMerged(file: file, servers: servers, previouslyManaged: previouslyManaged, secrets: secrets)
    }

    /// `history` receives the previous version of every client file this write changed, once the
    /// whole write succeeded; `nil` keeps no history (the tests of the write itself).
    static func apply(previews: [MCPPreview], project: URL, history: URL? = nil) throws {
        let fm = FileManager.default
        // Scratch copies for this write only; removed whether it succeeds or fails.
        let backup = SkillboxService.scratchDirectory()
        defer { if !KeptScratch.contains(backup) { try? fm.removeItem(at: backup) } }
        var state = try manifest(project)
        var written = try digests(project)
        var originals: [(file: URL, backup: URL?, existed: Bool)] = []
        try protectGeneratedFiles(project, previews: previews)
        do {
            for preview in previews {
                try writeManaged(preview.content, to: URL(fileURLWithPath: preview.file), backupPrefix: preview.tool.rawValue + "-", backup: backup, originals: &originals)
                if let stalePath = preview.staleFile, let staleContent = preview.staleContent {
                    try writeManaged(staleContent, to: URL(fileURLWithPath: stalePath), backupPrefix: preview.tool.rawValue + "-stale-", backup: backup, originals: &originals)
                }
                let names = Set(state[preview.tool.rawValue] ?? []).subtracting(preview.removed).union(preview.added)
                state[preview.tool.rawValue] = Array(names).sorted()
                written[preview.tool.rawValue] = try entryDigests(tool: preview.tool, text: preview.content, jsonc: preview.file.hasSuffix(".jsonc"), names: Array(names))
            }
            // A manifest with nothing managed anywhere is clutter, exactly like the files above;
            // it disappears together with an emptied .skillbox directory.
            state = state.filter { !$0.value.isEmpty }
            written = written.filter { !$0.value.isEmpty }
            // Written like the files above, so a failure here puts all of them back together.
            func json(_ value: [String: Any]) throws -> String {
                guard !value.isEmpty else { return "" }
                return String(decoding: try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys]), as: UTF8.self)
            }
            let manifestURL = project.appending(path: ".skillbox/mcp-manifest.json")
            try writeManaged(json(written), to: digestsURL(project), backupPrefix: "", backup: backup, originals: &originals)
            try writeManaged(json(state), to: manifestURL, backupPrefix: "", backup: backup, originals: &originals)
            let directory = manifestURL.deletingLastPathComponent()
            if let leftovers = try? fm.contentsOfDirectory(atPath: directory.path), leftovers.allSatisfy({ $0 == ".DS_Store" }) {
                try? fm.removeItem(at: directory)
            }
        } catch {
            var report = RollbackReport()
            for original in originals.reversed() {
                report.attempt(original.file.lastPathComponent) {
                    if fm.fileExists(atPath: original.file.path) { try fm.removeItem(at: original.file) }
                    if original.existed, let saved = original.backup { try fm.copyItem(at: saved, to: original.file) }
                }
            }
            // The scratch copy is normally dropped by `defer`; a rollback that failed is the one
            // case where it has to outlive the call, so the path in the message points at it.
            if !report.succeeded { KeptScratch.keep(backup) }
            throw report.error(after: error, keeping: report.succeeded ? nil : backup.path)
        }
        guard let history else { return }
        // Agentbox's own manifests are not the user's configuration and have no history.
        for original in originals where original.existed && !original.file.path.contains("/.skillbox/") {
            guard let saved = original.backup else { continue }
            // The project write already succeeded; a full disk here must not report it as failed.
            try? MCPHistory.record(previous: saved, of: original.file, in: history)
        }
    }

    /// One managed file for `apply`: backed up first, skipped when already identical, removed when
    /// the content is empty. Skipping identical writes keeps a no-op sync from churning files, and
    /// removal is what retires an empty scaffold instead of leaving it in the repository.
    private static func writeManaged(_ content: String, to file: URL, backupPrefix: String, backup: URL, originals: inout [(file: URL, backup: URL?, existed: Bool)]) throws {
        let fm = FileManager.default
        let existed = fm.fileExists(atPath: file.path)
        if existed, (try? String(contentsOf: file, encoding: .utf8)) == content { return }
        if !existed, content.isEmpty { return }
        var backupFile: URL?
        if existed {
            try fm.createDirectory(at: backup, withIntermediateDirectories: true)
            let copy = backup.appending(path: backupPrefix + file.lastPathComponent)
            try fm.copyItem(at: file, to: copy); backupFile = copy
        }
        originals.append((file, backupFile, existed))
        if content.isEmpty {
            try fm.removeItem(at: file)
        } else {
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard let data = content.data(using: .utf8) else { throw SkillboxError.mcpConflict("nie można zakodować \(file.lastPathComponent)") }
            // Resolved local values (tokens) end up here, so the file is private like `mcp.json`.
            try SkillboxStore.writeData(data, to: file, restricted: true)
        }
    }

    private static func manifest(_ project: URL) throws -> [String: [String]] {
        let url = project.appending(path: ".skillbox/mcp-manifest.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        return try JSONDecoder().decode([String: [String]].self, from: Data(contentsOf: url))
    }

    private static func jsonMerged(file: URL, path: [String], servers: [MCPServer], tool: Tool, previouslyManaged: Set<String>, secrets: [String: String]) throws -> String {
        var root: [String: Any] = [:]
        var original: String?
        if FileManager.default.fileExists(atPath: file.path) {
            let raw = try String(contentsOf: file, encoding: .utf8)
            original = raw
            let parseable = file.pathExtension == "jsonc" ? stripJSONComments(raw) : raw
            guard let data = parseable.data(using: .utf8), let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw SkillboxError.mcpConflict("\(file.lastPathComponent) nie jest poprawnym JSON/JSONC") }
            root = object
        }
        var current = root
        // An emptied entries map takes its key with it, and a file left with nothing at all is
        // reported as "" so the caller removes it instead of writing an empty scaffold.
        if path.count == 1 {
            var entries = current[path[0]] as? [String: Any] ?? [:]
            try mergeJSONEntries(&entries, servers: servers, tool: tool, previouslyManaged: previouslyManaged, secrets: secrets)
            if entries.isEmpty { current.removeValue(forKey: path[0]) } else { current[path[0]] = entries }
            root = current
        } else {
            var parent = current[path[0]] as? [String: Any] ?? [:]
            var entries = parent[path[1]] as? [String: Any] ?? [:]
            try mergeJSONEntries(&entries, servers: servers, tool: tool, previouslyManaged: previouslyManaged, secrets: secrets)
            if entries.isEmpty { parent.removeValue(forKey: path[1]) } else { parent[path[1]] = entries }
            if parent.isEmpty { current.removeValue(forKey: path[0]) } else { current[path[0]] = parent }
            root = current
        }
        guard !root.isEmpty else { return "" }
        // A JSONC file exists precisely to carry comments, and re-serializing the whole document
        // deletes every one of them without a word. Only the managed key is spliced into the
        // original text; everything the user wrote around it — comments, key order, formatting —
        // stays byte for byte. Anything the splice cannot place safely falls through to the plain
        // re-serialization below, which is still correct, just less considerate.
        if file.pathExtension == "jsonc", let original, path.count == 1,
           let spliced = splicedTopLevelKey(original, key: path[0], value: root[path[0]]) {
            return spliced
        }
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self) + "\n"
    }

    /// `text` with one top-level key replaced, inserted, or (for `value == nil`) removed, leaving
    /// every other byte of the document untouched. `nil` when the document is not a plain object or
    /// the key sits somewhere this simple splice cannot reason about.
    static func splicedTopLevelKey(_ text: String, key: String, value: Any?) -> String? {
        let chars = Array(text)
        guard let open = firstStructural(chars, from: 0), chars[open] == "{" else { return nil }
        let rendered: String?
        if let value {
            guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return nil }
            // Indented one level, so a spliced object lines up with the keys already in the file.
            rendered = String(decoding: data, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false).joined(separator: "\n  ")
        } else {
            rendered = nil
        }
        if let found = topLevelPair(chars, key: key) {
            guard let rendered else {
                // The pair goes, and with it the comma that only existed to separate it. Removing
                // the *last* pair leaves the comma in front of it behind as a trailing one, which
                // JSONC allows and `stripJSONComments` already normalizes away before parsing —
                // cheaper than a backwards scan that has to reason about comment lines.
                var end = found.end
                if let next = firstStructural(chars, from: end), chars[next] == "," { end = next + 1 }
                return String(chars[0..<found.start]) + String(chars[end...])
            }
            return String(chars[0..<found.start]) + "\"\(key)\": " + rendered + String(chars[found.end...])
        }
        guard let rendered else { return text }
        // A key the file does not have yet goes in first, so it is visible rather than buried.
        let empty = firstStructural(chars, from: open + 1).map { chars[$0] == "}" } ?? false
        let entry = "\n  \"\(key)\": " + rendered + (empty ? "\n" : ",")
        return String(chars[0...open]) + entry + String(chars[(open + 1)...])
    }

    /// Offset of the first character that is neither whitespace nor a comment, at or after `from`.
    private static func firstStructural(_ chars: [Character], from: Int) -> Int? {
        var index = from
        while index < chars.count {
            let char = chars[index]
            if char.isWhitespace { index += 1; continue }
            if char == "/", index + 1 < chars.count, chars[index + 1] == "/" {
                index += 2; while index < chars.count && chars[index] != "\n" { index += 1 }; continue
            }
            if char == "/", index + 1 < chars.count, chars[index + 1] == "*" {
                index += 2
                while index + 1 < chars.count && !(chars[index] == "*" && chars[index + 1] == "/") { index += 1 }
                index = min(index + 2, chars.count); continue
            }
            return index
        }
        return nil
    }

    /// Offsets of one `"key": value` pair directly inside the root object: from the key's opening
    /// quote to just past the end of its value.
    private static func topLevelPair(_ chars: [Character], key: String) -> (start: Int, end: Int)? {
        guard let open = firstStructural(chars, from: 0), chars[open] == "{" else { return nil }
        var index = open + 1
        while let position = firstStructural(chars, from: index) {
            if chars[position] == "}" { return nil }
            guard chars[position] == "\"", let keyEnd = endOfString(chars, from: position) else { return nil }
            let name = String(chars[(position + 1)..<(keyEnd - 1)])
            guard let colon = firstStructural(chars, from: keyEnd), chars[colon] == ":" else { return nil }
            guard let valueStart = firstStructural(chars, from: colon + 1), let valueEnd = endOfValue(chars, from: valueStart) else { return nil }
            if name == key { return (position, valueEnd) }
            guard let next = firstStructural(chars, from: valueEnd) else { return nil }
            if chars[next] == "," { index = next + 1 } else if chars[next] == "}" { return nil } else { return nil }
        }
        return nil
    }

    /// Offset just past the closing quote of the string starting at `from`.
    private static func endOfString(_ chars: [Character], from: Int) -> Int? {
        var index = from + 1
        while index < chars.count {
            if chars[index] == "\\" { index += 2; continue }
            if chars[index] == "\"" { return index + 1 }
            index += 1
        }
        return nil
    }

    /// Offset just past the end of the value starting at `from`.
    private static func endOfValue(_ chars: [Character], from: Int) -> Int? {
        switch chars[from] {
        case "\"": return endOfString(chars, from: from)
        case "{", "[":
            var depth = 0, index = from
            while index < chars.count {
                let char = chars[index]
                if char == "\"" { guard let after = endOfString(chars, from: index) else { return nil }; index = after; continue }
                if char == "/", index + 1 < chars.count, chars[index + 1] == "/" || chars[index + 1] == "*" {
                    guard let after = firstStructural(chars, from: index) else { return nil }
                    index = after; continue
                }
                if char == "{" || char == "[" { depth += 1 }
                if char == "}" || char == "]" { depth -= 1; if depth == 0 { return index + 1 } }
                index += 1
            }
            return nil
        default:
            var index = from
            while index < chars.count, !",}]".contains(chars[index]), !chars[index].isWhitespace { index += 1 }
            return index
        }
    }

    private static func mergeJSONEntries(_ entries: inout [String: Any], servers: [MCPServer], tool: Tool, previouslyManaged: Set<String>, secrets: [String: String]) throws {
        let desired = Set(servers.map(\.name))
        for old in previouslyManaged.subtracting(desired) { entries.removeValue(forKey: old) }
        for server in servers {
            let value = try jsonServer(server, tool: tool, secrets: secrets)
            if let existing = entries[server.name], !previouslyManaged.contains(server.name) {
                // An entry that already says exactly what Agentbox would write is taken over: the
                // file does not change, and from now on the entry is managed. Only a different one
                // is someone's own work and stops the synchronization.
                guard let current = existing as? [String: Any], NSDictionary(dictionary: current).isEqual(to: value) else {
                    throw SkillboxError.mcpConflict("\(server.name) jest już w pliku, nie jest zarządzany przez Agentbox i różni się od wersji z biblioteki — usuń ten wpis albo zmień nazwę serwera w bibliotece")
                }
            }
            entries[server.name] = value
        }
    }

    private static func jsonServer(_ server: MCPServer, tool: Tool, secrets: [String: String]) throws -> [String: Any] {
        let resolvedEnv = try resolved(server.literalEnvironment, secretRefs: server.secretEnvironment, secrets: secrets, server: server.name)
        let resolvedHeaders = try resolved(server.literalHeaders, secretRefs: server.secretHeaders, secrets: secrets, server: server.name)
        if server.transport == .stdio {
            if tool == .claude {
                var value: [String: Any] = ["command": server.command, "args": server.arguments]
                var env = resolvedEnv; env.merge(server.environment.mapValues { "${\($0)}" }) { _, reference in reference }
                if !env.isEmpty { value["env"] = env }
                return value
            }
            var value: [String: Any] = ["type": "local", "command": [server.command] + server.arguments]
            var env = resolvedEnv; env.merge(server.environment.mapValues { "{env:\($0)}" }) { _, reference in reference }
            if !env.isEmpty { value["environment"] = env }
            return value
        }
        var value: [String: Any] = ["type": tool == .claude ? server.transport.rawValue : "remote", "url": server.url]
        var headers = resolvedHeaders
        headers.merge(Dictionary(uniqueKeysWithValues: server.headers.map { key, env in
                let reference = tool == .claude ? "${\(env)}" : "{env:\(env)}"
                return (key, key.lowercased() == "authorization" ? "Bearer \(reference)" : reference)
            })) { _, reference in reference }
        if let account = server.secretHeaders?["Authorization"], let token = secrets[account] { headers["Authorization"] = "Bearer \(token)" }
        if !headers.isEmpty { value["headers"] = headers }
        return value
    }

    /// The text with the managed marker block removed; unchanged when there is no block.
    private static func strippedManagedBlock(_ text: String) -> String {
        guard let startRange = text.range(of: start), let endRange = text.range(of: end), startRange.lowerBound < endRange.upperBound else { return text }
        var result = text
        result.removeSubrange(startRange.lowerBound..<endRange.upperBound)
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func codexMerged(file: URL, servers: [MCPServer], previouslyManaged: Set<String>, secrets: [String: String]) throws -> String {
        var existing = try SkillboxService.existingText(at: file)
        existing = strippedManagedBlock(existing)
        let ownedNames = Set(servers.map(\.name))
        for name in ownedNames where !previouslyManaged.contains(name) && declaresCodexServer(existing, name: name) { throw SkillboxError.mcpConflict("\(name) istnieje w config.toml poza blokiem Agentboxa (# >>> skillbox managed MCP >>>) — usuń ten wpis albo zmień nazwę serwera w bibliotece") }
        // With nothing left to manage the block disappears entirely; a file that held only the
        // block is reported as "" and removed by the caller.
        guard !servers.isEmpty else { return existing.isEmpty ? "" : existing + "\n" }
        var block = [start]
        for server in servers {
            block.append("[mcp_servers.\(tomlKey(server.name))]")
            if server.transport == .stdio {
                block.append("command = \(toml(server.command))")
                if !server.arguments.isEmpty { block.append("args = [\(server.arguments.map(toml).joined(separator: ", "))]") }
                // Codex accepts a bare name to forward a same-named variable, or
                // { name = "...", source = "..." } to read it from a differently named one.
                let entries = server.environment.sorted { $0.key < $1.key }.map { key, source in
                    key == source ? toml(key) : "{ name = \(toml(key)), source = \(toml(source)) }"
                }
                if !entries.isEmpty { block.append("env_vars = [\(entries.joined(separator: ", "))]") }
                let env = try resolved(server.literalEnvironment, secretRefs: server.secretEnvironment, secrets: secrets, server: server.name)
                if !env.isEmpty { block.append("env = { \(env.sorted { $0.key < $1.key }.map { "\(tomlKey($0.key)) = \(toml($0.value))" }.joined(separator: ", ")) }") }
            } else {
                block.append("url = \(toml(server.url))")
                var headers = server.headers
                // Matched case-insensitively, like the JSON renderers: HTTP header names are.
                if let key = headers.keys.first(where: { $0.lowercased() == "authorization" }), let bearer = headers.removeValue(forKey: key) {
                    block.append("bearer_token_env_var = \(toml(bearer))")
                }
                if !headers.isEmpty { block.append("env_http_headers = { \(headers.sorted { $0.key < $1.key }.map { "\(tomlKey($0.key)) = \(toml($0.value))" }.joined(separator: ", ")) }") }
                var literal = try resolved(server.literalHeaders, secretRefs: server.secretHeaders, secrets: secrets, server: server.name)
                if let account = server.secretHeaders?["Authorization"], let token = secrets[account] { literal["Authorization"] = "Bearer \(token)" }
                if !literal.isEmpty { block.append("http_headers = { \(literal.sorted { $0.key < $1.key }.map { "\(tomlKey($0.key)) = \(toml($0.value))" }.joined(separator: ", ")) }") }
            }
            block.append("")
        }
        block.append(end)
        return ([existing, block.joined(separator: "\n")].filter { !$0.isEmpty }.joined(separator: "\n\n")) + "\n"
    }

    /// What Vibe can write without silently losing a token or a transport.
    static func vibeSupports(_ server: MCPServer) -> Bool {
        switch server.transport {
        case .stdio: return server.environment.isEmpty
        case .http: return server.headers.count <= 1
        case .sse: return false
        }
    }

    /// `.vibe/config.toml` keeps servers as an array of tables merged by `name`. The block goes at the
    /// end of the file, because every key after a `[[mcp_servers]]` header belongs to that server.
    ///
    /// Vibe passes a stdio server only a fixed handful of variables (PATH, HOME…) and expands no
    /// `${VAR}` anywhere, and its one environment-backed value is a single HTTP header
    /// (`api_key_env`). A server that does not fit never gets here: `vibeSupports` leaves it out.
    private static func vibeMerged(file: URL, servers: [MCPServer], previouslyManaged: Set<String>, secrets: [String: String]) throws -> String {
        var existing = try SkillboxService.existingText(at: file)
        existing = strippedManagedBlock(existing)
        // Only before the first table header is a key top-level; inside a table it is something else.
        let topLevel = existing.components(separatedBy: .newlines).prefix { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("[") }
        if !servers.isEmpty, topLevel.contains(where: { $0.range(of: "^[ \t]*mcp_servers[ \t]*=", options: .regularExpression) != nil }) {
            throw SkillboxError.mcpConflict("\(file.lastPathComponent) zapisuje mcp_servers jako tablicę w jednej linii — zamień ją na bloki [[mcp_servers]], żeby Agentbox mógł dopisać własne")
        }
        let declared = vibeServerNames(existing)
        for server in servers {
            if declared.contains(server.name) && !previouslyManaged.contains(server.name) { throw SkillboxError.mcpConflict("\(server.name) istnieje w config.toml poza blokiem Agentboxa (# >>> skillbox managed MCP >>>) — usuń ten wpis albo zmień nazwę serwera w bibliotece") }
        }
        guard !servers.isEmpty else { return existing.isEmpty ? "" : existing + "\n" }
        var block = [start]
        for server in servers {
            block.append("[[mcp_servers]]")
            block.append("name = \(toml(server.name))")
            switch server.transport {
            case .stdio:
                block.append("transport = \"stdio\"")
                block.append("command = \(toml(server.command))")
                if !server.arguments.isEmpty { block.append("args = [\(server.arguments.map(toml).joined(separator: ", "))]") }
                let env = try resolved(server.literalEnvironment, secretRefs: server.secretEnvironment, secrets: secrets, server: server.name)
                if !env.isEmpty { block.append("env = { \(env.sorted { $0.key < $1.key }.map { "\(tomlKey($0.key)) = \(toml($0.value))" }.joined(separator: ", ")) }") }
            case .http:
                block.append("transport = \"streamable-http\"")
                block.append("url = \(toml(server.url))")
                var auth = ["type = \"static\""]
                if let (key, variable) = server.headers.first {
                    auth.append("api_key_env = \(toml(variable))")
                    // Vibe's defaults are `Authorization` and `Bearer {token}`, which is exactly how
                    // an Authorization reference is stored; any other header carries the bare value.
                    if key.lowercased() != "authorization" { auth.append("api_key_header = \(toml(key))"); auth.append("api_key_format = \"{token}\"") }
                }
                var literal = try resolved(server.literalHeaders, secretRefs: server.secretHeaders, secrets: secrets, server: server.name)
                if let account = server.secretHeaders?["Authorization"], let token = secrets[account] { literal["Authorization"] = "Bearer \(token)" }
                if !literal.isEmpty { auth.append("headers = { \(literal.sorted { $0.key < $1.key }.map { "\(tomlKey($0.key)) = \(toml($0.value))" }.joined(separator: ", ")) }") }
                if auth.count > 1 { block.append("auth = { \(auth.joined(separator: ", ")) }") }
            case .sse: break // left out by `vibeSupports`
            }
            block.append("")
        }
        block.append(end)
        return ([existing, block.joined(separator: "\n")].filter { !$0.isEmpty }.joined(separator: "\n\n")) + "\n"
    }

    /// `name` values of the `[[mcp_servers]]` tables the user wrote. A plain line scan, like
    /// `declaresCodexServer`: enough to stop a sync before it shadows one of them.
    private static func vibeServerNames(_ text: String) -> Set<String> {
        var names: Set<String> = [], inServer = false
        for line in text.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.hasPrefix("[") { inServer = line.replacingOccurrences(of: " ", with: "").hasPrefix("[[mcp_servers]]"); continue }
            guard inServer, let match = line.firstMatch(of: /^name\s*=\s*["']([^"']*)["']/) else { continue }
            names.insert(String(match.1))
        }
        return names
    }

    /// The repository a project lives in — at its top or anywhere below it — with the directory
    /// holding `info/exclude` and the project's path inside the repository ("" at the top).
    ///
    /// Only a `.git` directly in the project used to count, so a package inside a monorepo got its
    /// MCP files written with no exclusion at all. Git itself looks upward, and so does this.
    static func gitRepository(containing project: URL) throws -> (info: URL, relativePath: String)? {
        let fm = FileManager.default
        let resolved = project.resolvingSymlinksInPath().standardizedFileURL.path
        var directory = resolved
        while true {
            if fm.fileExists(atPath: (directory as NSString).appendingPathComponent(".git")) {
                guard let info = try gitInfoDirectory(URL(fileURLWithPath: directory)) else { return nil }
                let relative = directory == resolved ? "" : String(resolved.dropFirst(directory == "/" ? 1 : directory.count + 1))
                return (info, relative)
            }
            let parent = (directory as NSString).deletingLastPathComponent
            guard !parent.isEmpty, parent != directory else { return nil }
            directory = parent
        }
    }

    /// A path written literally into a gitignore pattern.
    static func gitignoreEscaped(_ path: String) -> String {
        var out = ""
        for character in path {
            if "\\*?[".contains(character) { out.append("\\") }
            out.append(character)
        }
        return out
    }

    /// Where this repository keeps `info/exclude`, or `nil` when the project is not a repository.
    ///
    /// In a linked worktree — and in a submodule — `.git` is a *file* holding `gitdir: <path>`, not
    /// a directory. Checking for `.git/info` therefore found nothing and the function returned
    /// quietly, leaving generated MCP files (which may hold resolved secrets) unprotected while the
    /// interface promised otherwise. A repository whose exclude directory cannot be located is an
    /// error rather than a silent skip, for the same reason.
    static func gitInfoDirectory(_ project: URL) throws -> URL? {
        let fm = FileManager.default
        let dotGit = project.appending(path: ".git")
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: dotGit.path, isDirectory: &isDirectory) else { return nil }
        if isDirectory.boolValue { return dotGit.appending(path: "info") }
        guard let text = try? String(contentsOf: dotGit, encoding: .utf8),
              let line = text.split(whereSeparator: \.isNewline).first(where: { $0.hasPrefix("gitdir:") }) else {
            throw SkillboxError.unsafePath("nie można ustalić katalogu Git dla \(project.path) — wygenerowane pliki MCP nie zostałyby wykluczone z repozytorium")
        }
        let path = line.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespaces)
        let gitDirectory = path.hasPrefix("/") ? URL(fileURLWithPath: path) : project.appending(path: path).standardizedFileURL
        guard fm.fileExists(atPath: gitDirectory.path) else {
            throw SkillboxError.unsafePath("katalog Git \(gitDirectory.path) wskazany przez \(dotGit.path) nie istnieje")
        }
        // `info/exclude` is one file for the whole repository, kept in the *common* directory —
        // `git rev-parse --git-path info/exclude` resolves to it. A linked worktree's own directory
        // has an `info/` too, and writing there produced a file Git never reads: the exclusion
        // looked applied while `git check-ignore` still said the generated file was tracked-able.
        // `commondir` is how Git itself finds its way back, so it is what is followed here.
        guard let commonPath = try? String(contentsOf: gitDirectory.appending(path: "commondir"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines), !commonPath.isEmpty else {
            return gitDirectory.appending(path: "info")
        }
        let common = commonPath.hasPrefix("/") ? URL(fileURLWithPath: commonPath) : gitDirectory.appending(path: commonPath).standardizedFileURL
        return common.appending(path: "info")
    }

    /// Matches `[mcp_servers.name]` and `[mcp_servers."name"]`, with or without surrounding spaces.
    /// A literal string search missed the quoted form and produced a duplicate table that Codex
    /// then refused to parse.
    private static func declaresCodexServer(_ text: String, name: String) -> Bool {
        let escaped = NSRegularExpression.escapedPattern(for: name)
        let pattern = "(?m)^[ \t]*\\[[ \t]*mcp_servers[ \t]*\\.[ \t]*(\(escaped)|\"\(escaped)\")[ \t]*\\]"
        return text.range(of: pattern, options: .regularExpression) != nil
    }

    /// A TOML basic string. Control characters have to be escaped rather than written raw: a
    /// multi-line argument or an environment value with a tab produced a `config.toml` that Codex
    /// could no longer parse — and it was Agentbox's own managed block that broke it.
    private static func toml(_ value: String) -> String {
        var out = "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if scalar.value < 0x20 || scalar.value == 0x7F { out += String(format: "\\u%04X", scalar.value) }
                else { out.unicodeScalars.append(scalar) }
            }
        }
        return out + "\""
    }
    private static func tomlKey(_ value: String) -> String { value.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil ? value : toml(value) }

    private static func resolved(_ literals: [String: String]?, secretRefs: [String: String]?, secrets: [String: String], server: String) throws -> [String: String] {
        var result = literals ?? [:]
        for (key, account) in secretRefs ?? [:] {
            guard let value = secrets[account] else { throw SkillboxError.mcpConflict("brak sekretu \(key) dla serwera \(server)") }
            result[key] = value
        }
        return result
    }

    /// Keeps generated files out of the repository.
    ///
    /// Also called for a project whose files are already current: a repository initialized after
    /// the last sync, or an exclude file someone tidied, must get the protection back even though
    /// no managed byte changes.
    static func protectGeneratedFiles(_ project: URL, previews: [MCPPreview]) throws {
        try exclude([".mcp.json", ".codex/config.toml", "opencode.json", "opencode.jsonc", ".vibe/config.toml", ".skillbox/", ".codex/hooks.json", ".claude/settings.local.json"], in: project,
                    marker: "# Skillbox MCP configs (mogą zawierać lokalne sekrety)")
    }

    /// Keeps `.agents/skills` out of a repository that keeps the other skill folders out.
    ///
    /// 0.51.0 moved three clients' copies there, and a `.gitignore` listing `.claude/` and `.codex/`
    /// knows nothing about it: the skills would turn up as untracked and the next `git add -A` would
    /// publish them. A repository that shares its skills on purpose ignores none of the folders, so
    /// nothing is excluded there.
    static func protectSharedSkills(_ project: URL) throws {
        guard try gitRepository(containing: project) != nil else { return }
        let shared = ".agents/skills"
        let others = Tool.allCases.flatMap { [$0.projectSkillsPath, $0.legacyProjectSkillsPath].compactMap { $0 } }.filter { $0 != shared }
        let ignored: String
        do { ignored = try ProcessRunner.run("/usr/bin/git", ["-C", project.path, "check-ignore", "--"] + (others + [shared]).map { $0 + "/x" }) }
        // Git answers "none of them" with status 1 and no output; a real failure says something.
        catch SkillboxError.commandFailed(let text) where text.isEmpty { return }
        guard !ignored.split(whereSeparator: \.isNewline).contains(Substring(shared + "/x")) else { return }
        try exclude([shared + "/"], in: project, marker: "# Agentbox: wspólne kopie skilli")
    }

    private static func exclude(_ names: [String], in project: URL, marker: String) throws {
        guard let repository = try gitRepository(containing: project) else { return }
        let info = repository.info
        try FileManager.default.createDirectory(at: info, withIntermediateDirectories: true)
        let url = info.appending(path: "exclude")
        var text = try SkillboxService.existingText(at: url)
        // A project at the top of its repository keeps the patterns it always had. One deeper in a
        // repository gets them anchored to its own folder: `.codex/config.toml` has a slash inside,
        // so Git reads it relative to the repository root and it would never match the project's.
        let entries = repository.relativePath.isEmpty ? names : names.map { "/" + gitignoreEscaped(repository.relativePath) + "/" + $0 }
        let present = Set(text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) })
        let missing = entries.filter { !present.contains($0) }
        guard !missing.isEmpty else { return }
        if !text.isEmpty && !text.hasSuffix("\n") { text += "\n" }
        if !text.contains(marker) { text += marker + "\n" }
        text += missing.joined(separator: "\n") + "\n"
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    private static func stripJSONComments(_ input: String) -> String {
        let chars = Array(input); var output = ""; var index = 0; var inString = false; var escaped = false
        while index < chars.count {
            let char = chars[index]
            if inString {
                output.append(char)
                if escaped { escaped = false } else if char == "\\" { escaped = true } else if char == "\"" { inString = false }
                index += 1; continue
            }
            if char == "\"" { inString = true; output.append(char); index += 1; continue }
            if char == "/", index + 1 < chars.count, chars[index + 1] == "/" {
                index += 2; while index < chars.count && chars[index] != "\n" { index += 1 }; continue
            }
            if char == "/", index + 1 < chars.count, chars[index + 1] == "*" {
                index += 2; while index + 1 < chars.count && !(chars[index] == "*" && chars[index + 1] == "/") { index += 1 }; index = min(index + 2, chars.count); continue
            }
            output.append(char); index += 1
        }
        let clean = Array(output); var normalized = ""; index = 0; inString = false; escaped = false
        while index < clean.count {
            let char = clean[index]
            if inString {
                normalized.append(char)
                if escaped { escaped = false } else if char == "\\" { escaped = true } else if char == "\"" { inString = false }
                index += 1; continue
            }
            if char == "\"" { inString = true; normalized.append(char); index += 1; continue }
            if char == "," {
                var lookahead = index + 1
                while lookahead < clean.count && clean[lookahead].isWhitespace { lookahead += 1 }
                if lookahead < clean.count && (clean[lookahead] == "}" || clean[lookahead] == "]") { index += 1; continue }
            }
            normalized.append(char); index += 1
        }
        return normalized
    }
}
