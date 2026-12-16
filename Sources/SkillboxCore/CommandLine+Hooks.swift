import Foundation

extension AgentboxCommand {
    /// The library half of hooks: what exists and what it runs. Where it goes is `assign` and
    /// `project set --hooks`, and writing it is `sync`, as for every other kind.
    static func hook(_ rest: [String], service: SkillboxService, args: [String], environment: [String: String] = ProcessInfo.processInfo.environment) async throws -> [String] {
        guard let action = rest.first else { throw UsageError(hookUsage) }
        switch action {
        case "list":
            let hooks = try await service.libraryHooks()
            if wantsJSON(args) { return try json(hooks) }
            guard !hooks.isEmpty else { return ["Biblioteka nie ma jeszcze hooków"] }
            var lines: [String] = []
            for hook in hooks {
                let usage = try await service.usage(ofHook: hook.id)
                lines.append("\(hook.name)\t\(describe(hook))\t\(usage.summary ?? "nieprzypisany")")
                lines.append("  \(hook.command)")
            }
            return lines
        case "events":
            return HookDefinition.knownEvents.map { event in
                "\(event)\t" + HookDefinition.clients.filter { HookDefinition.supports($0, event: event) }.map(\.rawValue).joined(separator: ", ")
            }
        case "add" where rest.count >= 2:
            guard let event = option("--event", in: args), let command = option("--command", in: args) else { throw UsageError(usage("hook add")) }
            let hook = HookDefinition(name: rest[1], event: event, matcher: option("--matcher", in: args) ?? "", command: command,
                                      timeout: try hookTimeout(args) ?? nil, tools: try hookTools(args) ?? HookDefinition.clients)
            let saved = try await service.saveHook(hook)
            return ["Dodano hook \(saved.name) (\(describe(saved))). Przypisz go: agentbox assign hook \(saved.name) --add <projekt> albo --global on"]
        case "set" where rest.count >= 2:
            var hook = try await resolveHook(rest[1], service: service)
            if let name = option("--name", in: args) { hook.name = name }
            if let event = option("--event", in: args) { hook.event = event }
            if let matcher = option("--matcher", in: args) { hook.matcher = matcher }
            if let command = option("--command", in: args) { hook.command = command }
            if let timeout = try hookTimeout(args) { hook.timeout = timeout }
            if let tools = try hookTools(args) { hook.tools = tools }
            let saved = try await service.saveHook(hook)
            return ["Zapisano hook \(saved.name) (\(describe(saved))). Zsynchronizuj miejsca, które go używają."]
        case "remove" where rest.count >= 2:
            var hooks: [HookDefinition] = []
            for name in rest.dropFirst() { hooks.append(try await resolveHook(name, service: service)) }
            var lines: [String] = []
            for hook in hooks {
                let usage = try await service.usage(ofHook: hook.id)
                lines.append("Usunięto hook \(hook.name)" + (usage.summary.map { " — był wybrany przez: \($0); zniknie z ich plików przy synchronizacji" } ?? ""))
            }
            try await service.deleteHooks(ids: hooks.map(\.id))
            return lines
        case "check":
            let results = try await service.checkHooks(environment: environment)
            if wantsJSON(args) { return try json(results) }
            guard !results.isEmpty else { return ["Biblioteka nie ma jeszcze hooków"] }
            var lines: [String] = []
            for result in results {
                lines.append("\(result.hasErrors ? "✗" : result.problems.isEmpty ? "✓" : "!") \(result.hook)")
                lines += result.problems.map { "    \($0.severity == .error ? "✗" : "!") \($0.message)" }
            }
            let errors = results.filter(\.hasErrors).count
            lines.append("Sprawdzono \(PolishNoun.hook(results.count)): błędy w \(errors), ostrzeżenia w \(results.filter { !$0.hasErrors && !$0.problems.isEmpty }.count)")
            guard errors == 0 else { throw PartialFailure(lines: lines, errorDescription: "\(PolishNoun.hook(errors)) z błędami") }
            return lines
        case "usage" where rest.count >= 2:
            let hook = try await resolveHook(rest[1], service: service)
            let report = try await service.usage(ofHook: hook.id)
            guard let summary = report.summary else { return ["Hook \(hook.name) nie jest przypisany do niczego"] }
            return ["Hook \(hook.name) — używany przez: \(summary)"] + report.projects.map { "  \($0)" }
        default: throw UsageError(hookUsage)
        }
    }

    static func resolveHook(_ name: String, service: SkillboxService) async throws -> HookDefinition {
        guard let hook = try await service.libraryHooks().first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
            throw SkillboxError.invalidInput("hooka \(name) nie ma w bibliotece — sprawdź agentbox hook list")
        }
        return hook
    }

    static func describe(_ hook: HookDefinition) -> String {
        hook.event + (hook.matcher.isEmpty ? "" : " [\(hook.matcher)]") + " · " + hook.tools.map(\.rawValue).joined(separator: ", ")
            + (hook.timeout.map { " · \($0) s" } ?? "")
    }

    /// `nil` when the option is absent; an empty value clears the limit.
    static func hookTimeout(_ args: [String]) throws -> Int?? {
        guard let value = option("--timeout", in: args) else { return nil }
        guard !value.isEmpty else { return .some(nil) }
        guard let seconds = Int(value) else { throw UsageError("--timeout przyjmuje liczbę sekund, nie \(value)") }
        return .some(seconds)
    }

    static func hookTools(_ args: [String]) throws -> [Tool]? {
        guard option("--tools", in: args) != nil else { return nil }
        return try csv("--tools", in: args).map(tool)
    }
}
