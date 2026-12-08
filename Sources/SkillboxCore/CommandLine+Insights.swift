import Foundation

/// Trash, usage analysis, audit, library Git and the built-in skill — the commands added in 0.54.0.
extension AgentboxCommand {
    /// `--json`: one document instead of lines, for scripts and agents. Dates are ISO 8601.
    static func json<T: Encodable>(_ value: T) throws -> [String] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return [String(decoding: try encoder.encode(value), as: UTF8.self)]
    }

    static func wantsJSON(_ args: [String]) -> Bool { args.contains("--json") }

    /// The words of a command without its `--options` and their values.
    static func positionals(_ words: [String], valued: Set<String> = []) -> [String] {
        var result: [String] = [], skip = false
        for word in words {
            if skip { skip = false; continue }
            if word.hasPrefix("--") { skip = valued.contains(word); continue }
            result.append(word)
        }
        return result
    }

    static func shortDate(_ date: Date?) -> String {
        guard let date else { return "—" }
        return date.formatted(.iso8601.year().month().day())
    }

    static func trash(_ words: [String], service: SkillboxService, args: [String]) async throws -> [String] {
        let rest = positionals(words)
        switch rest.first {
        case "list":
            let items = try await service.trashedSkills()
            if wantsJSON(args) { return try json(items) }
            guard !items.isEmpty else { return ["Kosz jest pusty."] }
            return items.map { "\($0.skill.id)\t\(shortDate($0.deletedAt))\t\($0.entry)\($0.problem.map { "\t✗ \($0)" } ?? "")" }
                + ["Usunięte skille są w koszu \(SkillboxService.trashRetentionDays) dni. Przywracasz: agentbox trash restore <skill>"]
        case "restore" where rest.count >= 2:
            let skill = try await service.restoreTrashedSkill(rest[1])
            return ["Przywrócono skill \(skill.id). Przypisania do projektów ustaw ponownie (agentbox project set …)."]
        case "empty":
            let count = try await service.trashedSkills().count
            guard args.contains("--yes") else { return ["Opróżnienie kosza usunie na zawsze: \(PolishNoun.skill(count)).", "Dodaj --yes, aby opróżnić."] }
            try await service.emptyTrash()
            return ["Opróżniono kosz: \(PolishNoun.skill(count))"]
        default: throw UsageError(help(under: ["trash"]))
        }
    }

    static func analyze(_ rest: [String], service: SkillboxService, args: [String], home: URL) async throws -> [String] {
        let days = try option("--days", in: args).map { raw -> Int in
            guard let value = Int(raw), value > 0 else { throw SkillboxError.invalidInput("--days to liczba dni większa od zera") }
            return value
        } ?? 30
        var places = try await service.analyzeSkills(home: home, days: days)
        if let name = positionals(rest, valued: ["--days"]).first {
            places = places.filter { $0.place == name }
            guard !places.isEmpty else { throw SkillboxError.projectNotFound(name) }
        }
        if wantsJSON(args) { return try json(places) }
        var lines = ["Użycie z ostatnich \(days) dni (logi Claude Code i Codex). Koszt: tokeny opisów ładowane w każdej sesji."]
        for place in places where !place.skills.isEmpty {
            lines.append("\(place.place)\t\(PolishNoun.skill(place.skills.count))\t~\(place.tokens) tokenów\tnieużywane: \(place.unused.count)\tlista Claude Code: \(place.listingCharacters)/\(place.listingLimit) znaków")
            if place.isOverListingLimit {
                lines.append("  ! lista skilli przekracza budżet Claude Code — najrzadziej używane stracą opisy; odepnij nieużywane albo podnieś skillListingBudgetFraction w ~/.claude/settings.json")
            }
            lines += place.skills.map { "  \($0.skill)\t~\($0.tokens)\tużyć: \($0.usage.count)\tostatnio: \(shortDate($0.usage.lastUsed))" }
        }
        let library = try await service.skillUsage(home: home, days: days)
        let idle = library.filter { $0.usage.count == 0 }.map(\.skill)
        lines.append("Nieużywane w bibliotece (\(idle.count)): " + (idle.isEmpty ? "—" : idle.joined(separator: ", ")))
        return lines
    }

    static func audit(_ rest: [String], service: SkillboxService, args: [String]) async throws -> [String] {
        let ids = positionals(rest)
        let findings = try await service.auditSkills(ids: ids.isEmpty ? nil : ids)
        if wantsJSON(args) { return try json(findings) }
        guard !findings.isEmpty else { return ["Audyt nie znalazł podejrzanych wzorców."] }
        let lines = findings.map { "\($0.severity == .critical ? "✗" : "!") \($0.skill)/\($0.file):\($0.line)\t\($0.rule)\n    \($0.excerpt)" }
        let critical = findings.filter { $0.severity == .critical }.count
        guard critical == 0 else { throw PartialFailure(lines: lines, errorDescription: "krytyczne znaleziska: \(critical) — przejrzyj te skille przed użyciem") }
        return lines
    }

    static func lint(_ rest: [String], service: SkillboxService, args: [String]) async throws -> [String] {
        let ids = positionals(rest)
        let findings = try await service.lintSkills(ids: ids.isEmpty ? nil : ids)
        if wantsJSON(args) { return try json(findings) }
        guard !findings.isEmpty else { return ["Lint nie znalazł problemów."] }
        let lines = findings.map { "\($0.severity == .error ? "✗" : "!") \($0.skill)\t\($0.rule): \($0.message)" }
            + ["Skille z uwagami: \(Set(findings.map(\.skill)).count)"]
        let errors = findings.filter { $0.severity == .error }.count
        guard errors == 0 else { throw PartialFailure(lines: lines, errorDescription: "błędy: \(errors)") }
        return lines
    }

    /// Findings for skills just added or updated, as warnings under the command's own report.
    static func auditLines(_ ids: [String], service: SkillboxService) async -> [String] {
        guard !ids.isEmpty, let findings = try? await service.auditSkills(ids: ids), !findings.isEmpty else { return [] }
        return ["! Audyt: \(findings.count) podejrzanych miejsc — szczegóły: agentbox audit \(Set(findings.map(\.skill)).sorted().joined(separator: " "))"]
            + findings.prefix(5).map { "  \($0.severity == .critical ? "✗" : "!") \($0.skill)/\($0.file):\($0.line) \($0.rule)" }
    }

    static func gitCommand(_ words: [String], service: SkillboxService, args: [String]) async throws -> [String] {
        let rest = positionals(words, valued: ["--message"])
        switch rest.first {
        case "status":
            let status = try await service.libraryGitStatus()
            if wantsJSON(args) { return try json(status) }
            guard status.initialized else { return ["Biblioteka nie jest repozytorium Git. Włączysz: agentbox git init <adres repozytorium>"] }
            return ["Gałąź: \(status.branch ?? "—")", "Zdalne: \(status.remote ?? "brak")", "Niezapisane zmiany: \(status.changes)", "Do wypchnięcia: \(status.ahead.map(String.init) ?? "—")"]
        case "init":
            try await service.initLibraryGit(remote: rest.count >= 2 ? rest[1] : nil)
            return ["Biblioteka jest repozytorium Git. Trafiają do niego tylko skills/, catalog.json i docs.json — projekty, wybory i mcp.json (tokeny) zostają na tym Macu."]
        case "push":
            let committed = try await service.pushLibraryGit(message: option("--message", in: args))
            return [committed ? "Zapisano zmiany i wypchnięto bibliotekę." : "Brak nowych zmian; wypchnięto wcześniejsze commity."]
        case "pull":
            try await service.pullLibraryGit()
            return ["Pobrano bibliotekę. Pliki w projektach zmieni dopiero synchronizacja: agentbox sync all --dry-run"]
        default: throw UsageError(help(under: ["git"]))
        }
    }

    static func builtinSkill(service: SkillboxService, args: [String]) async throws -> [String] {
        let result = try await service.installBuiltInSkill(replace: args.contains("--replace"))
        return [result.created ? "Dodano do biblioteki skill \(result.skill.id)." : "Odświeżono skill \(result.skill.id).",
                "Przypisz go tam, gdzie chcesz zarządzać Agentboxem z rozmowy, np. agentbox sync global --skills \(result.skill.id),…"]
    }

    /// `mcp list --json` without values: names of variables and headers only, never tokens.
    struct ServerSummary: Encodable {
        let name: String, transport: String, enabled: Bool, command: String?, arguments: [String]?, url: String?, tags: [String]
        let variables: [String], headers: [String], literalKeys: [String]
        init(_ server: MCPServer) {
            name = server.name; transport = server.transport.rawValue; enabled = server.enabled; tags = server.tags ?? []
            command = server.transport == .stdio ? server.command : nil; arguments = server.transport == .stdio ? server.arguments : nil
            // A query string can carry a key (`?key=…`); the summary never shows values.
            url = server.transport == .stdio ? nil : ProcessRunner.redacted(server.url).components(separatedBy: "?").first.map { server.url.contains("?") ? $0 + "?…" : $0 }
            variables = server.environment.values.sorted(); headers = server.headers.keys.sorted()
            literalKeys = ((server.literalEnvironment ?? [:]).keys.map { $0 } + (server.literalHeaders ?? [:]).keys.map { $0 }).sorted()
        }
    }
}
