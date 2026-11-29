import Foundation

extension AgentboxCommand {
    static func mcp(_ rest: [String], service: SkillboxService, args: [String]) async throws -> [String] {
        guard let action = rest.first else { throw UsageError(mcpUsage) }
        let config = try await service.mcpConfiguration()
        switch action {
        case "list":
            return config.servers.map { "server\t\($0.name)\t\($0.transport.rawValue)\t\(($0.tags ?? []).joined(separator: ","))" }
        case "server" where rest.count >= 3 && rest[1] == "add":
            let name = rest[2]
            if let url = option("--url", in: args) {
                try await service.saveMCPServer(MCPServer(name: name, transport: .http, url: url, headers: map("--headers", in: args), tags: csv("--tags", in: args)))
            } else if let command = option("--command", in: args) {
                try await service.saveMCPServer(MCPServer(name: name, transport: .stdio, command: command, arguments: csv("--args", in: args), environment: map("--env", in: args), tags: csv("--tags", in: args)))
            } else { throw SkillboxError.invalidInput("podaj --url lub --command") }
            return ["Dodano serwer \(name)"]
        case "server" where rest.count >= 3 && ["enable", "disable", "duplicate", "tag", "edit"].contains(rest[1]):
            guard var server = config.servers.first(where: { $0.name == rest[2] }) else { throw SkillboxError.mcpConflict("serwer MCP nie istnieje: \(rest[2])") }
            switch rest[1] {
            case "enable", "disable":
                server.enabled = rest[1] == "enable"
                try await service.saveMCPServer(server)
                return ["\(server.enabled ? "Włączono" : "Wyłączono") serwer \(server.name) — uruchom agentbox sync all, żeby zapisać zmianę w projektach"]
            case "duplicate":
                guard rest.count >= 4 else { throw UsageError(mcpUsage) }
                return ["Skopiowano \(server.name) jako \(try await service.duplicateMCPServer(id: server.id, name: rest[3]).name)"]
            case "tag":
                server.tags = Array(rest.dropFirst(3))
                try await service.saveMCPServer(server)
                return ["Zapisano tagi serwera \(server.name)"]
            default:
                // The same JSON `mcp export <serwer>` prints; tags and the on/off switch stay as they are.
                guard let file = option("--file", in: args) else { throw UsageError(mcpUsage) }
                let updated = try await service.updateMCPServerJSON(server.id, name: option("--name", in: args) ?? server.name, json: try readText(file), enabled: server.enabled, tags: server.tags ?? [])
                return ["Zapisano serwer \(updated.name)"]
            }
        case "import" where rest.count >= 2:
            let text = try readText(rest[1])
            let chosen = option("--servers", in: args).map { _ in Set(csv("--servers", in: args)) }
            let parsed = try await service.analyzeMCPJSON(text).servers
            // A mistyped name would otherwise import less than asked, without a word.
            if let missing = chosen?.subtracting(parsed.map(\.name)), !missing.isEmpty {
                throw SkillboxError.invalidInput("w pliku nie ma serwerów: \(missing.sorted().joined(separator: ", ")) — nic nie zaimportowano")
            }
            let found = parsed.filter { chosen?.contains($0.name) ?? true }
            let existing = Set(config.servers.map(\.name))
            guard args.contains("--yes") else {
                return ["Serwery w pliku: \(found.count)"] + found.map { "  \($0.name)\t\($0.transport.rawValue)\t\(existing.contains($0.name) ? "zastąpi istniejący (tagi i włączenie zostają)" : "nowy")" }
                    + ["Dodaj --yes, aby zapisać je w bibliotece."]
            }
            let imported = try await service.importMCPJSON(text, serverNames: chosen)
            return ["Zaimportowano \(PolishNoun.server(imported.servers.count)): \(imported.servers.map(\.name).joined(separator: ", "))"]
        // Plain JSON on standard output, so it can go straight to a file; values appear as stored,
        // tokens included — the help says so.
        case "export":
            guard rest.count >= 2 else { return [try await service.exportMCPConfigurationJSON(config.servers)] }
            guard let server = config.servers.first(where: { $0.name == rest[1] }) else { throw SkillboxError.mcpConflict("serwer MCP nie istnieje: \(rest[1])") }
            return [try await service.exportMCPServerJSON(server.id)]
        case "usage" where rest.count >= 2:
            guard let server = config.servers.first(where: { $0.name == rest[1] }) else { throw SkillboxError.mcpConflict("serwer MCP nie istnieje: \(rest[1])") }
            let report = try await service.usage(ofServer: server.id)
            guard let summary = report.summary else { return ["Serwer \(server.name) nie jest przypisany do niczego"] }
            return ["Serwer \(server.name) — używany przez: \(summary)"] + report.projects.map { "  \($0)" }
        case "server" where rest.count >= 3 && rest[1] == "remove":
            let name = rest[2]
            guard let server = config.servers.first(where: { $0.name == name }) else { throw SkillboxError.mcpConflict("serwer MCP nie istnieje: \(name)") }
            try await service.deleteMCPServer(id: server.id)
            return ["Usunięto serwer \(name)"]
        case "assign" where rest.count >= 2:
            let project = try await resolve(rest[1], service: service)
            let names = Set(csv("--servers", in: args))
            // `mcp assign` replaces the assignment, so a mistyped name must stop it rather than
            // quietly become "no servers".
            let unknown = names.subtracting(config.servers.map(\.name))
            guard unknown.isEmpty else { throw SkillboxError.mcpConflict("nieznane serwery MCP: \(unknown.sorted().joined(separator: ", ")) — nic nie zmieniono") }
            try await service.setMCPServers(projectID: project.id, serverIDs: config.servers.filter { names.contains($0.name) }.map(\.id), tags: csv("--tags", in: args))
            return ["Przypisano serwery MCP"]
        case "preview" where rest.count >= 2:
            let project = try await resolve(rest[1], service: service)
            return ["Uwaga: podgląd pokazuje wartości wprost, łącznie z tokenami — nie wklejaj go w publicznych miejscach."]
                + (try await service.previewMCP(projectID: project.id).flatMap { ["--- \($0.file)", $0.content] })
        case "sync" where rest.count >= 2:
            let project = try await resolve(rest[1], service: service)
            _ = try await service.syncMCP(projectID: project.id)
            return ["Zsynchronizowano MCP"]
        case "global" where rest.count >= 2:
            return try await mcpGlobal(Array(rest.dropFirst()), service: service, args: args)
        default: throw UsageError(mcpUsage)
        }
    }


    /// `agentbox mcp global ...` — the per-project opt-out for MCP servers a tool already considers
    /// global (Codex's `~/.codex/config.toml`, shared with the ChatGPT desktop app; Claude Code's
    /// user scope). Agentbox only reads those files; disabling one writes a small override into the
    /// project instead of touching the global file itself.
    ///
    /// `--folder` addresses a parent folder's shared settings instead of a single project, which is
    /// the only way to reach a project that inherits from one — its own record holds no MCP
    /// selection to change.
    static func mcpGlobal(_ rest: [String], service: SkillboxService, args: [String]) async throws -> [String] {
        guard let action = rest.first else { throw UsageError(mcpUsage) }
        if action == "defaults" { return try await mcpGlobalDefaults(rest, service: service) }
        guard rest.count >= 2 else { throw UsageError(mcpUsage) }
        let target = try await resolveGlobalTarget(rest[1], folder: args.contains("--folder"), service: service)
        switch action {
        case "list":
            let refs = try await service.globalMCPServers(selectionID: target.id, tools: target.tools)
            let disabled = try await service.disabledGlobalServers(selectionID: target.id)
            guard !refs.isEmpty else { return ["Brak globalnych serwerów MCP dla narzędzi \(target.name)"] }
            return refs.map { ref in
                let isOff = disabled[ref.tool]?.contains(ref.name) == true
                return "global\t\(ref.tool.rawValue)\t\(ref.name)\t\(isOff ? "wyłączony w projekcie" : "dziedziczony")"
            }
        case "disable" where rest.count >= 4, "enable" where rest.count >= 4:
            let parsedTool = try tool(rest[2])
            let name = rest[3]
            let turningOff = action == "disable"
            var names = Set((try await service.disabledGlobalServers(selectionID: target.id))[parsedTool] ?? [])
            if turningOff { names.insert(name) } else { names.remove(name) }
            // A project that follows a folder is rejected here rather than silently writing a record
            // nothing reads; the error names the folder and the exact command to use instead.
            if target.isFolder { try await service.setDisabledGlobalServers(selectionID: target.id, tool: parsedTool, names: Array(names)) }
            else { try await service.setDisabledGlobalServers(projectID: target.id, tool: parsedTool, names: Array(names)) }
            let verb = turningOff ? "Wyłączono" : "Włączono z powrotem"
            let sync = target.isFolder ? "agentbox sync all" : "agentbox sync project \(target.name)"
            return ["\(verb) \(name) (\(parsedTool.rawValue)) dla \(target.name) — uruchom `\(sync)`, żeby zapisać zmianę"]
        default: throw UsageError(mcpUsage)
        }
    }

    /// `agentbox mcp global defaults …` — what a newly added project or folder starts out opted out
    /// of. Existing projects are never touched by this; it only decides the starting point.
    static func mcpGlobalDefaults(_ rest: [String], service: SkillboxService) async throws -> [String] {
        let current = try await service.defaultDisabledGlobalServers()
        guard rest.count >= 4 else {
            guard !current.isEmpty else { return ["Nowe projekty nie startują z żadnym wyłączonym serwerem globalnym"] }
            return current.sorted { $0.key.rawValue < $1.key.rawValue }.flatMap { entry in
                entry.value.sorted().map { "default\t\(entry.key.rawValue)\t\($0)" }
            }
        }
        let parsedTool = try tool(rest[2])
        let name = rest[3]
        var names = Set(current[parsedTool] ?? [])
        switch rest[1] {
        case "add": names.insert(name)
        case "remove": names.remove(name)
        default: throw UsageError(mcpUsage)
        }
        try await service.setDefaultDisabledGlobalServers(tool: parsedTool, names: Array(names))
        let verb = rest[1] == "add" ? "będą startować z wyłączonym" : "nie będą już startować z wyłączonym"
        return ["Nowe projekty \(verb) \(name) (\(parsedTool.rawValue)); istniejące zostają bez zmian"]
    }

    /// Either a project or, with `--folder`, a parent folder whose settings its projects share.
    static func resolveGlobalTarget(_ name: String, folder: Bool, service: SkillboxService) async throws -> (id: UUID, name: String, tools: [Tool], isFolder: Bool) {
        guard folder else {
            let project = try await resolve(name, service: service)
            return (project.id, project.name, project.tools, false)
        }
        guard let root = try await service.projectRoots().first(where: { $0.name == name }) else { throw SkillboxError.projectNotFound("folder \(name)") }
        return (root.id, root.name, root.tools, true)
    }
}
