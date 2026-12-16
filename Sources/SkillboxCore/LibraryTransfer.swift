import Foundation

/// What to take out of the library or bring into it, named the way the library names things:
/// skill and document identifiers, server, plugin and hook names.
public struct LibraryTransferSelection: Sendable, Equatable {
    public var skills: [String]
    public var servers: [String]
    public var docs: [String]
    public var plugins: [String]
    public var hooks: [String]
    public init(skills: [String] = [], servers: [String] = [], docs: [String] = [], plugins: [String] = [], hooks: [String] = []) {
        self.skills = skills; self.servers = servers; self.docs = docs; self.plugins = plugins; self.hooks = hooks
    }
    public var isEmpty: Bool { skills.isEmpty && servers.isEmpty && docs.isEmpty && plugins.isEmpty && hooks.isEmpty }
}

public struct LibraryTransferItem: Identifiable, Hashable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case skill, server, doc, plugin, hook
        public var label: String {
            switch self {
            case .skill: "skill"
            case .server: "serwer MCP"
            case .doc: "dokument"
            case .plugin: "plugin"
            case .hook: "hook"
            }
        }
    }
    public var kind: Kind
    public var name: String
    /// Something with this name is already in the library; importing it replaces that.
    public var exists: Bool
    public var id: String { "\(kind.rawValue)/\(name)" }
    public init(kind: Kind, name: String, exists: Bool = false) { self.kind = kind; self.name = name; self.exists = exists }
}

/// What an export file holds, compared with the library it is about to be imported into.
public struct LibraryExportContents: Sendable {
    public var createdAt: Date
    public var applicationVersion: String
    public var items: [LibraryTransferItem]
    /// The file carries MCP servers, whose values (tokens included) are stored in plain text.
    public var hasServers: Bool { items.contains { $0.kind == .server } }
}

public struct LibraryImportResult: Sendable {
    public var added: [LibraryTransferItem] = []
    public var replaced: [LibraryTransferItem] = []
    /// Already in the library and left as it was, because replacing was not asked for.
    public var skipped: [LibraryTransferItem] = []
}

/// `agentbox-export.json` at the root of an export archive. Skill folders sit next to it under
/// `skills/<id>/`. Records are stored whole, so tags, Git sources and the `enabled` flag survive the
/// trip — which a `mcpServers` JSON or a copied skill folder cannot carry.
struct LibraryExportPackage: Codable {
    var formatVersion = 1
    var createdAt: Date
    var applicationVersion: String
    var skills: [Skill]
    var servers: [MCPServer]
    var docs: [AgentDoc]
    var plugins: [ClaudePluginDefinition]
    /// Missing in files written before 0.61.0.
    var hooks: [HookDefinition]?
}

extension SkillboxService {
    static let exportPackageFile = "agentbox-export.json"
    private static let identifierPattern = "^[a-z0-9]+(?:-[a-z0-9]+)*$"

    private static var transferEncoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    /// Writes the selected items to one zip archive at `destination`, replacing a file already
    /// there. The archive holds MCP values in plain text, so it is 0600 from the first byte it has
    /// outside a private folder.
    public func exportLibrary(_ selection: LibraryTransferSelection, to destination: URL, applicationVersion: String) async throws {
        guard !selection.isEmpty else { throw SkillboxError.invalidInput("nie wybrano niczego do eksportu") }
        let fm = FileManager.default
        let catalog = try await store.catalog()
        let mcp = try await store.mcpConfiguration()
        let docs = try await store.docsConfiguration()
        let secrets = try await store.secrets()
        let skills = try Self.picked(selection.skills, from: catalog.skills, name: \.id, kind: "skilla")
        let servers = try Self.picked(selection.servers, from: mcp.servers, name: \.name, kind: "serwera MCP").map { try Self.inliningSecrets($0, secrets) }
        let chosenDocs = try Self.picked(selection.docs, from: docs.docs, name: \.id, kind: "dokumentu")
        let plugins = try Self.picked(selection.plugins, from: catalog.claudePlugins ?? [], name: \.name, kind: "pluginu")
        let hooks = try Self.picked(selection.hooks, from: catalog.hooks ?? [], name: \.name, kind: "hooka")

        let stage = Self.scratchDirectory()
        try fm.createDirectory(at: stage, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: stage) }
        let content = stage.appending(path: "content")
        try fm.createDirectory(at: content.appending(path: "skills"), withIntermediateDirectories: true)
        for skill in skills {
            try SkillTree.read(try await skillDirectory(skill.id)).write(to: content.appending(path: "skills/\(skill.id)"))
        }
        let package = LibraryExportPackage(createdAt: .now, applicationVersion: applicationVersion, skills: skills, servers: servers, docs: chosenDocs, plugins: plugins, hooks: hooks)
        try Self.transferEncoder.encode(package).write(to: content.appending(path: Self.exportPackageFile))
        let archive = stage.appending(path: "export.zip")
        _ = try ProcessRunner.run("/usr/bin/ditto", ["-c", "-k", "--norsrc", content.path, archive.path])
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: archive.path)
        // Copied next to the destination first and renamed over it, so a failed copy never leaves a
        // half-written archive under the name the user chose.
        let temporary = destination.deletingLastPathComponent().appending(path: ".agentbox-export-\(UUID().uuidString).tmp")
        defer { try? fm.removeItem(at: temporary) }
        try fm.copyItem(at: archive, to: temporary)
        guard rename(temporary.path, destination.path) == 0 else {
            throw SkillboxError.commandFailed("nie można zapisać \(destination.path): \(String(cString: strerror(errno)))")
        }
    }

    /// Lists an export file's items, marking those the library already has.
    public func inspectLibraryExport(at url: URL) async throws -> LibraryExportContents {
        let (package, folder) = try openExport(url)
        defer { try? FileManager.default.removeItem(at: folder) }
        let catalog = try await store.catalog()
        let servers = try await store.mcpConfiguration().servers
        let docs = try await store.docsConfiguration().docs
        let plugins = catalog.claudePlugins ?? []
        let hooks = catalog.hooks ?? []
        let items = package.skills.map { skill in LibraryTransferItem(kind: .skill, name: skill.id, exists: catalog.skills.contains { $0.id == skill.id }) }
            + package.servers.map { server in LibraryTransferItem(kind: .server, name: server.name, exists: servers.contains { $0.name == server.name }) }
            + package.docs.map { doc in LibraryTransferItem(kind: .doc, name: doc.id, exists: docs.contains { $0.id == doc.id }) }
            + package.plugins.map { plugin in LibraryTransferItem(kind: .plugin, name: plugin.name, exists: plugins.contains { $0.name.caseInsensitiveCompare(plugin.name) == .orderedSame }) }
            + (package.hooks ?? []).map { hook in LibraryTransferItem(kind: .hook, name: hook.name, exists: hooks.contains { $0.name.caseInsensitiveCompare(hook.name) == .orderedSame }) }
        return LibraryExportContents(createdAt: package.createdAt, applicationVersion: package.applicationVersion, items: items)
    }

    /// Brings items from an export file into the library as one operation: the skill folders and
    /// the three metadata files are written together, after one recovery snapshot, or not at all.
    ///
    /// `selection` `nil` takes everything in the file. An item the library already has is skipped
    /// unless `replacingExisting` — a replaced server, plugin or skill keeps its identity, so every
    /// project that uses it keeps using it.
    @discardableResult
    public func importLibrary(from url: URL, selection: LibraryTransferSelection? = nil, replacingExisting: Bool = false, dryRun: Bool = false) async throws -> LibraryImportResult {
        let (package, folder) = try openExport(url)
        defer { try? FileManager.default.removeItem(at: folder) }
        let wanted = selection ?? LibraryTransferSelection(skills: package.skills.map(\.id), servers: package.servers.map(\.name), docs: package.docs.map(\.id), plugins: package.plugins.map(\.name), hooks: (package.hooks ?? []).map(\.name))
        let skills = try Self.picked(wanted.skills, from: package.skills, name: \.id, kind: "skilla", in: "pliku eksportu")
        let servers = try Self.picked(wanted.servers, from: package.servers, name: \.name, kind: "serwera MCP", in: "pliku eksportu")
        let docs = try Self.picked(wanted.docs, from: package.docs, name: \.id, kind: "dokumentu", in: "pliku eksportu")
        let plugins = try Self.picked(wanted.plugins, from: package.plugins, name: \.name, kind: "pluginu", in: "pliku eksportu")
        let hooks = try Self.picked(wanted.hooks, from: package.hooks ?? [], name: \.name, kind: "hooka", in: "pliku eksportu")

        var catalog = try await store.catalog()
        var mcp = try await store.mcpConfiguration()
        var docsConfig = try await store.docsConfiguration()
        let library = await store.skillsDirectory
        var result = LibraryImportResult()
        var copies: [(source: URL, id: String)] = []
        func place(_ item: LibraryTransferItem, existing: Bool) -> Bool {
            if existing && !replacingExisting { result.skipped.append(item); return false }
            if existing { result.replaced.append(item) } else { result.added.append(item) }
            return true
        }

        for skill in skills {
            var incoming = skill
            incoming.updatedAt = .now
            // A local skill's source was a folder on the Mac that exported it. Here the library copy
            // is the original, exactly as for a skill created in the app.
            if incoming.source.kind == .local { incoming.source = SkillSource(kind: .local, location: library.appending(path: skill.id).path) }
            let index = catalog.skills.firstIndex { $0.id == skill.id }
            guard place(LibraryTransferItem(kind: .skill, name: skill.id, exists: index != nil), existing: index != nil) else { continue }
            if let index { catalog.skills[index] = incoming } else { catalog.skills.append(incoming) }
            copies.append((folder.appending(path: "skills/\(skill.id)"), skill.id))
        }
        for server in servers {
            let index = mcp.servers.firstIndex { $0.name == server.name }
            guard place(LibraryTransferItem(kind: .server, name: server.name, exists: index != nil), existing: index != nil) else { continue }
            var incoming = server
            // Projects point at servers by id. A replaced one keeps the library's id; a new one gets
            // its own, so it can never collide with an unrelated server here.
            incoming.id = index.map { mcp.servers[$0].id } ?? UUID()
            if let index { mcp.servers[index] = incoming } else { mcp.servers.append(incoming) }
        }
        for doc in docs {
            let index = docsConfig.docs.firstIndex { $0.id == doc.id }
            guard place(LibraryTransferItem(kind: .doc, name: doc.id, exists: index != nil), existing: index != nil) else { continue }
            var incoming = doc
            incoming.updatedAt = .now
            if let index { docsConfig.docs[index] = incoming } else { docsConfig.docs.append(incoming) }
        }
        var libraryPlugins = catalog.claudePlugins ?? []
        for plugin in plugins {
            let index = libraryPlugins.firstIndex { $0.name.caseInsensitiveCompare(plugin.name) == .orderedSame }
            guard place(LibraryTransferItem(kind: .plugin, name: plugin.name, exists: index != nil), existing: index != nil) else { continue }
            var incoming = plugin
            incoming.id = index.map { libraryPlugins[$0].id } ?? UUID()
            incoming = try Self.validated(incoming, among: libraryPlugins.filter { $0.id != incoming.id })
            if let index { libraryPlugins[index] = incoming } else { libraryPlugins.append(incoming) }
        }
        if !plugins.isEmpty { catalog.claudePlugins = libraryPlugins }
        var libraryHooks = catalog.hooks ?? []
        for hook in hooks {
            let index = libraryHooks.firstIndex { $0.name.caseInsensitiveCompare(hook.name) == .orderedSame }
            guard place(LibraryTransferItem(kind: .hook, name: hook.name, exists: index != nil), existing: index != nil) else { continue }
            var incoming = hook
            // Selections point at hooks by id: a replaced one keeps the library's, so projects keep it.
            incoming.id = index.map { libraryHooks[$0].id } ?? UUID()
            incoming = try Self.validated(incoming, among: libraryHooks.filter { $0.id != incoming.id })
            if let index { libraryHooks[index] = incoming } else { libraryHooks.append(incoming) }
        }
        if !hooks.isEmpty { catalog.hooks = libraryHooks }

        guard !dryRun, !(result.added.isEmpty && result.replaced.isEmpty) else { return result }
        let (savedCatalog, savedMCP, savedDocs) = (catalog, mcp, docsConfig)
        try await replacingLibrarySkills(copies) { try await self.store.save(savedCatalog, savedMCP, savedDocs) }
        return result
    }

    /// Unpacks an export archive into a private temporary folder and validates everything in it
    /// before anything reads it further. The caller removes the folder.
    private func openExport(_ url: URL) throws -> (LibraryExportPackage, URL) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { throw SkillboxError.invalidInput("nie ma pliku \(url.path)") }
        let folder = Self.scratchDirectory()
        try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        do {
            // ditto keeps every entry inside the folder (a `../` name lands inside) and writes no links.
            do { _ = try ProcessRunner.run("/usr/bin/ditto", ["-x", "-k", url.path, folder.path]) }
            catch { throw SkillboxError.invalidInput("\(url.lastPathComponent) nie jest archiwum eksportu Agentbox") }
            let manifest = folder.appending(path: Self.exportPackageFile)
            guard (try? fm.attributesOfItem(atPath: manifest.path)[.type] as? FileAttributeType) == .typeRegular else {
                throw SkillboxError.invalidInput("\(url.lastPathComponent) nie zawiera \(Self.exportPackageFile) — to nie jest eksport Agentbox")
            }
            let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
            let package: LibraryExportPackage
            do { package = try decoder.decode(LibraryExportPackage.self, from: Data(contentsOf: manifest)) }
            catch { throw SkillboxError.invalidInput("nie można odczytać \(Self.exportPackageFile): \(error.localizedDescription)") }
            try Self.validate(package, in: folder)
            return (package, folder)
        } catch {
            try? fm.removeItem(at: folder)
            throw error
        }
    }

    /// The identifiers in an export file come from outside, so each is checked before it becomes a
    /// path or a library record, and one bad entry refuses the whole file.
    static func validate(_ package: LibraryExportPackage, in folder: URL) throws {
        func refuse(_ text: String) -> Error { SkillboxError.invalidInput("plik eksportu: \(text) — nic nie zaimportowano") }
        guard package.formatVersion == 1 else { throw refuse("nieobsługiwana wersja formatu \(package.formatVersion)") }
        for (kind, names) in [("skill", package.skills.map(\.id)), ("serwer MCP", package.servers.map(\.name)), ("dokument", package.docs.map(\.id)), ("plugin", package.plugins.map { $0.name.lowercased() }), ("hook", (package.hooks ?? []).map { $0.name.lowercased() })] {
            guard Set(names).count == names.count else { throw refuse("powtórzony \(kind)") }
        }
        for skill in package.skills {
            guard skill.id.range(of: identifierPattern, options: .regularExpression) != nil, isSafeSkillID(skill.id) else { throw refuse("nieprawidłowy identyfikator skilla \(skill.id)") }
            if skill.source.kind == .git, !isAllowedGitLocation(skill.source.location) { throw refuse("niedozwolone źródło Git skilla \(skill.id)") }
            let directory = folder.appending(path: "skills/\(skill.id)")
            // A real folder, not a link to somewhere else on this Mac.
            guard (try? FileManager.default.attributesOfItem(atPath: directory.path)[.type] as? FileAttributeType) == .typeDirectory,
                  (try? FileManager.default.attributesOfItem(atPath: directory.appending(path: "SKILL.md").path)[.type] as? FileAttributeType) == .typeRegular else {
                throw refuse("brak folderu skilla \(skill.id) z plikiem SKILL.md")
            }
        }
        for server in package.servers {
            guard server.name.range(of: "^[a-zA-Z0-9_-]+$", options: .regularExpression) != nil else { throw refuse("nieprawidłowa nazwa serwera MCP \(server.name)") }
            if server.transport == .stdio, server.command.trimmingCharacters(in: .whitespaces).isEmpty { throw refuse("serwer \(server.name) nie ma polecenia") }
            if server.transport != .stdio, server.url.trimmingCharacters(in: .whitespaces).isEmpty { throw refuse("serwer \(server.name) nie ma adresu") }
            // An export never refers to `mcp-secrets.json`; values travel inside the server.
            guard (server.secretEnvironment ?? [:]).isEmpty, (server.secretHeaders ?? [:]).isEmpty else { throw refuse("serwer \(server.name) odwołuje się do mcp-secrets.json") }
        }
        for doc in package.docs {
            guard doc.id.range(of: identifierPattern, options: .regularExpression) != nil else { throw refuse("nieprawidłowy identyfikator dokumentu \(doc.id)") }
        }
        var plugins: [ClaudePluginDefinition] = []
        for plugin in package.plugins {
            do { plugins.append(try validated(plugin, among: plugins)) } catch { throw refuse("plugin \(plugin.name): \(error.localizedDescription)") }
        }
        var hooks: [HookDefinition] = []
        for hook in package.hooks ?? [] {
            do { hooks.append(try validated(hook, among: hooks)) } catch { throw refuse("hook \(hook.name): \(error.localizedDescription)") }
        }
    }

    /// The items `names` asks for, in that order. A name that is not there is an error rather than
    /// something quietly left out of the transfer.
    static func picked<T>(_ names: [String], from items: [T], name: (T) -> String, kind: String, in place: String = "bibliotece") throws -> [T] {
        try names.map { wanted in
            guard let item = items.first(where: { name($0) == wanted }) else { throw SkillboxError.invalidInput("w \(place) nie ma \(kind) \(wanted)") }
            return item
        }
    }

    /// Libraries from before 0.18.0 can keep a server's value in `mcp-secrets.json`. The export file
    /// travels alone, so the value goes inside the server as a local value, rendered as the client
    /// would see it.
    static func inliningSecrets(_ server: MCPServer, _ secrets: [String: String]) throws -> MCPServer {
        var copy = server
        for (key, account) in server.secretEnvironment ?? [:] {
            guard let value = secrets[account] else { throw SkillboxError.invalidInput("serwer \(server.name): brak wartości \(key) w mcp-secrets.json") }
            copy.literalEnvironment = (copy.literalEnvironment ?? [:]).merging([key: value]) { _, new in new }
        }
        for (key, account) in server.secretHeaders ?? [:] {
            guard let value = secrets[account] else { throw SkillboxError.invalidInput("serwer \(server.name): brak wartości \(key) w mcp-secrets.json") }
            copy.literalHeaders = (copy.literalHeaders ?? [:]).merging([key: key.lowercased() == "authorization" ? "Bearer \(value)" : value]) { _, new in new }
        }
        copy.secretEnvironment = nil
        copy.secretHeaders = nil
        return copy
    }
}
