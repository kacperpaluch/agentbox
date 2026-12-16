import Foundation

extension LibraryItemReference {
    public var allowsGlobal: Bool {
        switch self {
        case .skill, .document, .hook: true
        case .server, .plugin: false
        }
    }

    public func matches(_ selection: AttachmentSelection) -> Bool {
        switch self {
        case .skill(let id): selection.skillIDs.contains(id)
        case .document(let id): selection.docIDs.contains(id)
        case .server(let id): selection.serverIDs.contains(id)
        case .plugin(let id): selection.claudePluginIDs?.contains(id) == true
        case .hook(let id): selection.hookIDs?.contains(id) == true
        }
    }

    public func targets(in config: LocalConfiguration) -> Set<SelectionTarget> {
        var places = config.projects.map { SelectionTarget.project($0.id) }
        if allowsGlobal { places.append(.global) }
        return Set(places.filter { matches(config.storedSelection(for: $0)) })
    }

    // Count physical destinations, including the shared .agents folder only once per project.
    public func impact(targets: Set<SelectionTarget>, tools: [Tool], server: MCPServer? = nil) -> String {
        guard !targets.isEmpty else { return "Brak przypisań" }
        let global = targets.contains(.global)
        let count = targets.count - (global ? 1 : 0)
        let clients = tools.filter { tool in
            switch self {
            case .plugin: return tool == .claude
            case .hook: return HookDefinition.clients.contains(tool)
            case .server:
                guard let server, server.enabled else { return false }
                return tool != .vibe || MCPRenderer.vibeSupports(server)
            default: return true
            }
        }
        let places = count == 0 ? "Globalnie" : PolishNoun.project(count) + (global ? " + Ten Mac" : "")
        let base = places + " · klienci: \(clients.count)"
        let userFiles = global ? clients.count : 0
        switch self {
        case .skill: return base + " · katalogi: \(count * Set(clients.map(\.projectSkillsPath)).count + userFiles)"
        case .server: return base + " · pliki MCP: \(count * clients.count)"
        case .document: return base + " · pliki instrukcji: \(count + userFiles)"
        case .plugin: return base
        case .hook: return base + " · pliki hooków: \(count * clients.count + userFiles)"
        }
    }
}

extension SkillboxService {
    /// Apply only the toggled places. Other edits, including other items at the same place, survive.
    public func assign(_ item: LibraryItemReference, adding: Set<SelectionTarget>, removing: Set<SelectionTarget>,
                       replacingDocuments: Bool = false) async throws {
        guard adding.isDisjoint(with: removing) else { throw SkillboxError.invalidInput("sprzeczne przypisania") }
        let changed = adding.union(removing)
        guard item.allowsGlobal || !changed.contains(.global) else {
            throw SkillboxError.invalidInput("MCP i pluginy przypisuj tylko do projektów")
        }
        let exists: Bool
        switch item {
        case .skill(let id): exists = try await store.catalog().skills.contains { $0.id == id }
        case .server(let id): exists = try await store.mcpConfiguration().servers.contains { $0.id == id }
        case .document(let id): exists = try await store.docsConfiguration().docs.contains { $0.id == id }
        case .plugin(let id): exists = try await libraryClaudePlugins().contains { $0.id == id }
        case .hook(let id): exists = try await libraryHooks().contains { $0.id == id }
        }
        guard exists else { throw SkillboxError.invalidInput("elementu nie ma już w bibliotece") }
        var config = try await store.configuration()
        let known = Set(config.projects.map { SelectionTarget.project($0.id) }).union([.global])
        guard changed.isSubset(of: known) else { throw SkillboxError.invalidInput("projekt już nie istnieje") }
        var modified = false
        for target in changed {
            let add = adding.contains(target)
            var selection = config.storedSelection(for: target)
            if item.matches(selection) == add { continue }
            switch item {
            case .skill(let id):
                if add { selection.skillIDs.append(id) } else { selection.skillIDs.removeAll { $0 == id } }
            case .server(let id):
                if add { selection.serverIDs.append(id) } else { selection.serverIDs.removeAll { $0 == id } }
            case .plugin(let id):
                if add { selection.claudePluginIDs = (selection.claudePluginIDs ?? []) + [id] }
                else { selection.claudePluginIDs?.removeAll { $0 == id } }
            case .hook(let id):
                if add { selection.hookIDs = (selection.hookIDs ?? []) + [id] }
                else { selection.hookIDs?.removeAll { $0 == id } }
            case .document(let id):
                if add && !selection.docIDs.isEmpty && !replacingDocuments {
                    throw SkillboxError.invalidInput("miejsce ma już inny dokument. Potwierdź jego zastąpienie.")
                }
                selection.docIDs = add ? [id] : []
            }
            config.selections[target.storageKey] = Self.pruned(selection)
            modified = true
        }
        if modified { try await store.save(config) }
    }
}
