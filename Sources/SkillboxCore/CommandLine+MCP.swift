import Foundation

extension AgentboxCommand {
    static func mcp(_ rest: [String], service: SkillboxService, args: [String], home: URL = FileManager.default.homeDirectoryForCurrentUser) async throws -> [String] {
        guard let action = rest.first else { throw UsageError(mcpUsage) }
        let config = try await service.mcpConfiguration()
        switch action {
        case "list":
            if wantsJSON(args) { return try json(config.servers.map(ServerSummary.init)) }
            return config.servers.map { "server\t\($0.name)\t\($0.transport.rawValue)\t\(($0.tags ?? []).joined(separator: ","))" }
        case "check":
            var results = try await service.checkMCP()
            if args.contains("--live") || args.contains("--accept-tools") {
                results = SkillboxService.merging(live: try await service.checkMCPLive(acceptingTools: args.contains("--accept-tools")), into: results)
            }
            if wantsJSON(args) { return try json(results) }
            var lines: [String] = []
            for result in results {
                lines.append("\(result.hasErrors ? "✗" : result.problems.isEmpty ? "✓" : "!") \(result.server)" + (result.tools.map { "\tnarzędzia: \($0.tools.count), ~\($0.tokens) tokenów" } ?? ""))
                lines += result.problems.map { "    \($0.severity == .error ? "✗" : "!") \($0.message)" }
            }
            let errors = results.filter(\.hasErrors).count
            lines.append("Sprawdzono \(PolishNoun.server(results.count)): błędy w \(errors), ostrzeżenia w \(results.filter { !$0.hasErrors && !$0.problems.isEmpty }.count)")
            if let total = Optional(results.compactMap(\.tools).reduce(0) { $0 + $1.tokens }), total > 0 { lines.append("Definicje narzędzi: ~\(total) tokenów w każdej sesji, która ma wszystkie te serwery") }
            if results.contains(where: { !($0.tools?.changes.isEmpty ?? true) }) { lines.append("Zmienione narzędzia przyjmiesz jako nowy stan: agentbox mcp check --accept-tools") }
            guard errors == 0 else { throw PartialFailure(lines: lines, errorDescription: "\(PolishNoun.server(errors)) z błędami") }
            return lines
        case "env" where rest.count >= 3:
            let moved = try await service.moveMCPValueToEnvironment(serverName: rest[1], key: rest[2], variable: option("--var", in: args), home: home)
            return ["Przeniesiono \(rest[2]) serwera \(rest[1]) do zmiennej \(moved.variable) w \(moved.file.path) (0600).",
                    "Projekty dostaną odwołanie ${\(moved.variable)} przy następnej synchronizacji.",
                    "Żeby klienci widzieli zmienną, dodaj do ~/.zshenv: \(SkillboxService.mcpEnvironmentLoadLine(home: home))"]
        case "backups":
            let named = positionals(Array(rest.dropFirst()))
            let project = named.isEmpty ? nil : try await resolve(named[0], service: service)
            let backups = try await service.mcpBackups(projectPath: project?.path)
            if wantsJSON(args) { return try json(backups) }
            guard !backups.isEmpty else { return ["Brak kopii plików MCP."] }
            return backups.map { "\($0.id)\t\($0.createdAt.formatted(date: .numeric, time: .shortened))\t\($0.file)" }
        case "restore" where rest.count >= 2:
            let backup = try await service.restoreMCPBackup(rest[1])
            return ["Przywrócono \(backup.file) z kopii \(backup.createdAt.formatted(date: .numeric, time: .shortened)).",
                    "Następna synchronizacja uzna przywrócone wpisy za zmienione w projekcie i zatrzyma się — nadpiszesz je przez sync project <projekt> --overwrite."]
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
            let names = Array(rest.dropFirst(2))
            let ids = try names.map { name in
                guard let server = config.servers.first(where: { $0.name == name }) else { throw SkillboxError.mcpConflict("serwer MCP nie istnieje: \(name)") }
                return server.id
            }
            try await service.deleteMCPServers(ids: ids)
            return ["Usunięto \(PolishNoun.server(names.count)): \(names.joined(separator: ", "))"]
        case "preview" where rest.count >= 2:
            let project = try await resolve(rest[1], service: service)
            return ["Uwaga: podgląd pokazuje wartości wprost, łącznie z tokenami — nie wklejaj go w publicznych miejscach."]
                + (try await service.previewMCP(projectID: project.id).flatMap { ["--- \($0.file)", $0.content] })
        case "sync" where rest.count >= 2:
            let project = try await resolve(rest[1], service: service)
            _ = try await service.syncMCP(projectID: project.id)
            return ["Zsynchronizowano MCP"]
        default: throw UsageError(mcpUsage)
        }
    }
}
