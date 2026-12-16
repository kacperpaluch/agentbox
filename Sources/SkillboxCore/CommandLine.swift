import Foundation

/// Command dispatch for the `agentbox` executable.
///
/// This lives in SkillboxCore rather than the executable target so the tests can drive real
/// commands against a temporary library instead of only testing the service underneath them.
public enum AgentboxCommand {
    /// A command that ran to the end but did not do everything it was asked to — a project rolled
    /// back or skipped. Its lines are the full report; the process still has to exit non-zero, or
    /// automation takes a half-finished run for a successful one.
    public struct PartialFailure: LocalizedError {
        public let lines: [String]
        public let errorDescription: String?
    }

    /// A command typed wrong — missing arguments or an unknown name. It carries the usage text, and
    /// the executable exits with status 2, so a script cannot take a typo for a successful run.
    public struct UsageError: LocalizedError {
        public let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    /// Standard input as text. Bytes that are not UTF-8 are refused instead of becoming an empty skill.
    static func standardInputText() throws -> String {
        guard let text = String(data: FileHandle.standardInput.readDataToEndOfFile(), encoding: .utf8) else {
            throw SkillboxError.invalidInput("standardowe wejście nie jest tekstem UTF-8")
        }
        return text
    }

    /// The text behind `--file`: a path, or `-` for standard input.
    static func readText(_ file: String) throws -> String {
        file == "-" ? try standardInputText() : try String(contentsOf: URL(fileURLWithPath: file), encoding: .utf8)
    }

    static func requireAllSynced(_ lines: [String], outcomes: [ProjectSyncOutcome]) throws -> [String] {
        let failed = outcomes.filter { $0.state != .synced && $0.state != .upToDate }.count
        guard failed == 0 else { throw PartialFailure(lines: lines, errorDescription: "\(failed) z \(PolishNoun.projectGenitive(outcomes.count)) nie zostało zsynchronizowanych") }
        return lines
    }

    /// Runs one command and returns the lines it produced. Throwing means the command failed;
    /// `PartialFailure` carries the lines of a run that failed only in part.
    /// `home` and `environment` are the real ones in the executable; tests pass their own, so a
    /// command that touches `~/.config/agentbox/root` never reaches the user's.
    public static func run(_ args: [String], service: SkillboxService, home: URL = FileManager.default.homeDirectoryForCurrentUser, environment: [String: String] = ProcessInfo.processInfo.environment) async throws -> [String] {
        guard let command = args.first else { return [help] }
        if ["help", "--help", "-h"].contains(command) { return [help] }
        if args.contains("--help") || args.contains("-h") { return [help(forWords: args.filter { !$0.hasPrefix("-") })] }
        try rejectUnknownOptions(in: args)
        let rest = Array(args.dropFirst())
        switch command {
        case "list":
            if wantsJSON(args) { return try json(try await service.listSkills()) }
            return try await service.listSkills().map { "\($0.id)\t\($0.tags.joined(separator: ","))\t\($0.source.kind.rawValue)" }
        case "new" where rest.count >= 1:
            // `--file -` reads standard input, so a skill can be piped in from an editor or another
            // command instead of having to exist as a file first.
            let content = try option("--file", in: args).map(readText) ?? "Opisz tutaj, co skill ma robić.\n"
            let skill = try await service.createSkill(id: rest[0], name: option("--name", in: args) ?? "", description: option("--description", in: args) ?? "", content: content, tags: csv("--tags", in: args))
            return ["Utworzono skill \(skill.id)"]
        case "edit" where rest.count >= 1:
            guard let file = option("--file", in: args) else { throw UsageError(usage("edit")) }
            try await service.saveSkillMarkdown(skillID: rest[0], content: try readText(file))
            return ["Zapisano SKILL.md skilla \(rest[0])"]
        case "attach" where rest.count >= 2:
            let files = rest.dropFirst().filter { $0 != "--replace" }.map { URL(fileURLWithPath: $0) }
            try await service.addSkillFiles(skillID: rest[0], files: files, replacing: args.contains("--replace"))
            return ["Dodano do \(rest[0]): \(files.map(\.lastPathComponent).joined(separator: ", "))"]
        case "files" where rest.count >= 1:
            return try await service.skillFiles(skillID: rest[0]).map { "\($0.path)\t\($0.size)\t\($0.isExecutable ? "x" : "-")" }
        case "add":
            guard let value = rest.first else { throw SkillboxError.invalidInput("podaj ścieżkę lub URL") }
            let subpath = option("--path", in: args), branch = option("--branch", in: args), id = option("--id", in: args)
            // `git@host:user/repo` has neither `://` nor, always, a `.git` suffix; a folder that
            // happens to be spelled like one is still a folder.
            if value.contains("://") || value.hasSuffix(".git") || (SkillboxService.isAllowedGitLocation(value) && !FileManager.default.fileExists(atPath: value)) {
                let result = try await service.addGitCollection(url: value, subpath: subpath, branch: branch, id: id)
                var lines = ["Dodano \(result.imported.count): \(result.imported.map(\.id).joined(separator: ", "))"]
                if !result.skipped.isEmpty { lines.append("Pominięto \(result.skipped.count): " + result.skipped.map { "\($0.id) (\($0.reason))" }.joined(separator: "; ")) }
                return lines + (await auditLines(result.imported.map(\.id), service: service))
            }
            return ["Dodano \(try await service.addLocal(path: value, id: id).id)"]
        case "tag":
            guard rest.count >= 2 else { throw UsageError(usage("tag")) }
            try await service.setTags(skillID: rest[0], tags: Array(rest.dropFirst()))
            return ["Zapisano tagi"]
        case "tags":
            if rest.isEmpty {
                return try await service.tagSummaries().map { "\($0.name)\tskille: \($0.skills)\tserwery: \($0.servers)\tdokumenty: \($0.docs)" }
            }
            guard rest.count == 3, rest[0] == "rename" else { throw UsageError(usage("tags")) }
            let changed = try await service.renameTag(rest[1], to: rest[2])
            return ["Zmieniono \(rest[1]) na \(changed.name): skille \(changed.skills), serwery \(changed.servers), dokumenty \(changed.docs)"]
        case "update":
            guard let target = positionals(rest).first ?? (args.contains("--all") ? "--all" : nil) else { throw UsageError(usage("update")) }
            let plan = try await service.previewSkillUpdates(ids: target == "--all" ? nil : [target], overwrite: args.contains("--overwrite"))
            if args.contains("--dry-run") { return updatePreviewLines(plan) }
            // A critical finding waits for an explicit `--accept-audit`, like the unticked box in the window.
            let accepting = args.contains("--accept-audit")
            let accepted = plan.updates.filter { accepting || !$0.isBlocked }
            let updated = try await service.applySkillUpdates(accepted)
            try await service.recordUpstream(plan.scans, markingNewAsSeen: true)
            let blocked = accepting ? [] : plan.blocked
            let lines = updateLines(SkillUpdateResult(updated: updated, failed: plan.failed, unchanged: plan.unchanged))
                + accepted.filter(\.mergedLocalChanges).map { "  \($0.id): zachowano zmiany z biblioteki, scalone ze źródłem" }
                + accepted.flatMap { auditFindingLines($0.findings) }
                + blocked.map { "✗ \($0.id) — krytyczne znaleziska audytu: \($0.findings.filter { $0.severity == .critical }.count); przejrzyj: agentbox update \($0.id) --dry-run, przyjmij: --accept-audit" }
                + upstreamLines(plan)
            // A skill whose repository could not be reached was not updated; automation must see that.
            guard plan.failed.isEmpty, blocked.isEmpty else {
                throw PartialFailure(lines: lines, errorDescription: "nie zaktualizowano \(PolishNoun.skillGenitive(plan.failed.count + blocked.count))")
            }
            return lines
        case "delete" where rest.count == 1:
            try await service.deleteSkill(skillID: rest[0])
            return ["Usunięto skill \(rest[0])"]
        case "delete" where rest.count > 1:
            try await service.deleteSkills(skillIDs: rest)
            return ["Usunięto skille: \(rest.joined(separator: ", "))"]
        case "assign": return try await assign(rest, service: service)
        case "usage" where !rest.isEmpty:
            let report = try await service.usage(ofSkill: rest[0])
            guard let summary = report.summary else { return ["Skill \(rest[0]) nie jest przypisany do niczego"] }
            return ["Skill \(rest[0]) — używany przez: \(summary)"] + report.projects.map { "  \($0)" }
        // Skill folders written straight into the library's skills/ that the catalog does not list.
        case "adopt-library":
            let found = try await service.unregisteredSkills()
            guard !found.isEmpty else { return ["Brak niezarejestrowanych folderów w bibliotece."] }
            let ready = found.filter { $0.problem == nil }, blocked = found.filter { $0.problem != nil }
            let problems = blocked.map { "  ✗ \($0.id)\t\($0.problem!)" }
            guard args.contains("--yes") else {
                return ["Niezarejestrowane foldery w bibliotece: \(found.count)"] + ready.map { "  \($0.id)" } + problems
                    + (ready.isEmpty ? [] : ["Dodaj --yes, aby dodać je do biblioteki."])
            }
            let registered = ready.isEmpty ? [] : try await service.registerUnregisteredSkills(ready.map(\.id))
            let lines = ["Dodano \(registered.count): \(registered.map(\.id).joined(separator: ", "))"] + problems
            // A folder left out must be visible to automation, not just printed.
            guard blocked.isEmpty else { throw PartialFailure(lines: lines, errorDescription: "pominięto \(blocked.count) folderów") }
            return lines
        // `project adopt-changes` for this Mac: skills changed in a client's user directory.
        case "global" where rest.first == "adopt-changes":
            let drifted = try await service.driftedGlobalSkills()
            guard !drifted.isEmpty else { return ["Żaden zarządzany skill nie zmienił się na Tym Macu"] }
            guard args.contains("--yes") else {
                return ["Zmienione na Tym Macu: \(drifted.count)"]
                    + drifted.map { "  \($0.skillID)\t\($0.tool.rawValue)\t\($0.path)\($0.isGitBacked ? "\t(z Git — aktualizacja scali tę zmianę ze źródłem)" : "")" }
                    + ["Dodaj --yes, aby zastąpić kopie w bibliotece wersjami z Tego Maca."]
            }
            let adopted = try await service.adoptSkillChanges(drifted)
            return ["Przejęto zmiany: \(adopted.map(\.id).joined(separator: ", "))"]
        case "global": throw UsageError(help(under: ["global"]))
        case "tools":
            let cleaning = rest.contains("--clean"), words = rest.filter { $0 != "--clean" }
            if words.first == "set", words.count >= 2 {
                try await service.setEnabledTools(try words[1].split(separator: ",").map { try tool(String($0)) })
            } else if !words.isEmpty { throw UsageError(usage("tools")) }
            let enabled = try await service.enabledTools()
            var lines = Tool.allCases.map { "\(enabled.contains($0) ? "✓" : "–") \($0.rawValue)" }
            guard cleaning else { return lines }
            let cleanup = try await service.cleanDisabledTools()
            lines += cleanup.cleaned.map { "Usunięto z \($0.project): \(PolishNoun.item($0.items))" } + cleanup.failed.map { "✗ \($0.project) — \($0.reason)" }
            if cleanup.cleaned.isEmpty && cleanup.failed.isEmpty { lines.append("Projekty nie mają plików wyłączonych narzędzi") }
            guard cleanup.failed.isEmpty else { throw PartialFailure(lines: lines, errorDescription: "nie posprzątano: \(PolishNoun.project(cleanup.failed.count))") }
            return lines
        case "project": return try await project(rest, service: service, args: args)
        case "sync": return try await sync(rest, service: service, args: args, home: home, environment: environment)
        case "refresh": return try await refresh(service: service)
        case "mcp":
            if rest.first == "env" { try SkillboxService.requireUserDirectoriesWritable(libraryOverridden: environment["SKILLBOX_HOME"] != nil) }
            return try await mcp(rest, service: service, args: args, home: home)
        case "docs": return try await docs(rest, service: service, args: args)
        case "plugin", "plugins": return try await plugin(rest, service: service, args: args)
        case "hook", "hooks": return try await hook(rest, service: service, args: args, environment: environment)
        case "backup": return try await backup(rest, service: service, args: args)
        case "snapshot": return try await snapshot(rest, service: service, args: args)
        case "library": return try await library(rest, service: service, home: home, environment: environment)
        case "export": return try await export(rest, service: service, args: args)
        case "import": return try await importExport(rest, service: service, args: args)
        case "trash": return try await trash(rest, service: service, args: args)
        case "analyze": return try await analyze(rest, service: service, args: args, home: home)
        case "audit": return try await audit(rest, service: service, args: args)
        case "lint": return try await lint(rest, service: service, args: args)
        case "doctor": return try await doctor(service: service, args: args, home: home, environment: environment)
        case "git": return try await gitCommand(rest, service: service, args: args)
        case "builtin-skill": return try await builtinSkill(service: service, args: args)
        case "completion" where rest == ["zsh"]: return [zshCompletion()]
        default: throw UsageError("Nieznana komenda: \(command)\n\n" + help)
        }
    }

    static func tool(_ raw: String) throws -> Tool {
        guard let tool = Tool(rawValue: raw) else { throw SkillboxError.invalidInput("nieznane narzędzie \(raw) — użyj claude, codex, opencode albo vibe") }
        return tool
    }

    static func resolve(_ name: String, service: SkillboxService) async throws -> Project {
        guard let project = try await service.listProjects().first(where: { $0.name == name }) else { throw SkillboxError.projectNotFound(name) }
        return project
    }

    static func lines(for preview: ProjectSyncPreview) -> [String] {
        preview.skills.map { "  \($0.label): +\($0.added.count) ~\($0.updated.count) -\($0.removed.count) → \($0.target)" }
            + preview.mcp.map { "  \($0.tool.rawValue) MCP: +\($0.added.count) -\($0.removed.count) → \($0.file)" }
            + preview.docs.map { "  dokument: +\($0.added.count) -\($0.removed.count) → \($0.file)" }
            + preview.hooks.filter(\.changed).map { "  \($0.tool.rawValue) hooki: +\($0.added.count) ~\($0.updated.count) -\($0.removed.count) → \($0.file)" }
            + preview.edits.map { "! zmieniony w projekcie: \($0)" }
    }

    /// Accepts `--name value` and `--name=value`. The second form used to be ignored without an
    /// error, so `--args=-y,pkg` saved a server with no arguments.
    static func option(_ name: String, in args: [String]) -> String? {
        if let inline = args.first(where: { $0.hasPrefix(name + "=") }) { return String(inline.dropFirst(name.count + 1)) }
        guard let index = args.firstIndex(of: name), index + 1 < args.count else { return nil }
        return args[index + 1]
    }
    static func csv(_ name: String, in args: [String]) -> [String] {
        option(name, in: args)?.split(separator: ",").map(String.init) ?? []
    }
    static func map(_ name: String, in args: [String]) -> [String: String] {
        var result: [String: String] = [:]
        for item in csv(name, in: args) {
            let parts = item.split(separator: "=", maxSplits: 1).map(String.init)
            if parts.count == 2 { result[parts[0]] = parts[1] }
        }
        return result
    }
}
