import Foundation

extension AgentboxCommand {
    /// The library half of Claude Code plugins. Installing them is Claude Code's job and already
    /// happens during `sync`/`refresh`; what was missing here is everything that decides *what* gets
    /// installed — so a scripted `agentbox refresh` could apply a selection nobody could make
    /// without opening the app.
    static func plugin(_ rest: [String], service: SkillboxService, args: [String]) async throws -> [String] {
        guard let action = rest.first else { throw UsageError(pluginUsage) }
        switch action {
        case "list":
            let definitions = try await service.libraryClaudePlugins()
            if wantsJSON(args) { return try json(definitions) }
            guard !definitions.isEmpty else { return ["Biblioteka nie ma jeszcze definicji pluginów"] }
            var lines: [String] = []
            for definition in definitions {
                let usage = try await service.usage(ofPlugin: definition.id)
                lines.append("\(definition.name)\t\(definition.plugin)\t\(definition.marketplace.isEmpty ? "—" : definition.marketplace)\t\(definition.scope.rawValue)\t\(usage.summary ?? "nieprzypisany")")
            }
            return lines
        case "add" where rest.count >= 3:
            let scope = try pluginScope(option("--scope", in: args))
            let definition = ClaudePluginDefinition(name: rest[1], marketplace: option("--marketplace", in: args) ?? "", plugin: rest[2], scope: scope)
            try await service.addLibraryClaudePlugin(definition)
            return ["Dodano plugin \(definition.name) (\(definition.plugin), \(scope.rawValue))"]
        case "set" where rest.count >= 2:
            var definition = try await resolvePlugin(rest[1], service: service)
            if let name = option("--name", in: args) { definition.name = name }
            if let plugin = option("--plugin", in: args) { definition.plugin = plugin }
            if let marketplace = option("--marketplace", in: args) { definition.marketplace = marketplace }
            if let scope = option("--scope", in: args) { definition.scope = try pluginScope(scope) }
            try await service.updateLibraryClaudePlugin(definition)
            return ["Zapisano plugin \(definition.name) (\(definition.plugin), \(definition.scope.rawValue))"]
        case "remove" where rest.count >= 2:
            var definitions: [ClaudePluginDefinition] = []
            for name in rest.dropFirst() { definitions.append(try await resolvePlugin(name, service: service)) }
            var lines: [String] = []
            for definition in definitions {
                let usage = try await service.usage(ofPlugin: definition.id)
                lines.append("Usunięto definicję \(definition.name)" + (usage.summary.map { " — była wybrana przez: \($0)" } ?? ""))
            }
            try await service.deleteLibraryClaudePlugins(ids: definitions.map(\.id))
            // Claude Code owns what is already installed; Agentbox only stops asking for it.
            return lines + ["Pluginy zainstalowane wcześniej zostają w projektach."]
        case "update":
            var ids: [UUID]?
            if rest.count > 1 {
                var resolved: [UUID] = []
                for name in rest.dropFirst() { resolved.append(try await resolvePlugin(name, service: service).id) }
                ids = resolved
            }
            let lines = try await service.updateClaudePlugins(ids: ids)
            return lines.isEmpty ? ["Żaden wybrany plugin nie jest zainstalowany w projektach"] : lines
        default: throw UsageError(pluginUsage)
        }
    }

    /// Plugins are addressed by their library name, like documents are by id — a UUID is not
    /// something anyone types.
    static func resolvePlugin(_ name: String, service: SkillboxService) async throws -> ClaudePluginDefinition {
        let definitions = try await service.libraryClaudePlugins()
        if let match = definitions.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) { return match }
        guard let match = definitions.first(where: { $0.plugin == name }) else {
            throw SkillboxError.skillNotFound("plugin \(name)")
        }
        return match
    }

    static func pluginScope(_ value: String?) throws -> ClaudePluginScope {
        guard let value else { return .project }
        guard let scope = ClaudePluginScope(rawValue: value) else {
            throw SkillboxError.invalidInput("zakres pluginu to `project` albo `local`: \(value)")
        }
        return scope
    }

}
