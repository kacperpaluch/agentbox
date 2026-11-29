import Foundation

/// Command dispatch for the `agentbox` executable.
///
/// This lives in SkillboxCore rather than the executable target so the tests can drive real
/// commands against a temporary library instead of only testing the service underneath them.
public enum AgentboxCommand {
    public static let help = """
    Agentbox — skille i MCP dla Claude, Codex, OpenCode i Vibe
      agentbox add <folder|git-url> [--path subdir] [--branch main] [--id name]
      agentbox list | tag <skill> <tag...> | update <skill|--all> [--dry-run]
      agentbox new <id> [--name x] [--description y] [--tags a,b] [--file plik|-]
      agentbox edit <skill> --file plik|-
      agentbox attach <skill> <plik|folder...> [--replace] | files <skill>
      agentbox delete <skill...> | usage <skill>
      agentbox adopt-library [--yes]
      agentbox project add|set|own|follow|defaults|add-tool|list|status|explain|adopt|adopt-changes|unsync|remove|remove-missing ...
      agentbox project root-add|root-adopt|root-set|root-remove|roots|scan|adopt-new|ignore-new|unignore ...
      agentbox sync project <name> [--dry-run]
      agentbox sync all [--dry-run]
      agentbox sync global [--skills a,b] [--tags x] [--exclude a,b] [--docs id] [--tools claude,codex,opencode,vibe] [--dry-run]
      agentbox global adopt-changes [--yes]
      agentbox tools [set claude,codex]
      agentbox refresh
      agentbox mcp list|server|assign|preview|sync|import|export|usage|global ...
      agentbox docs list|new|edit|tag|delete|usage|assign|preview|sync ...
      agentbox plugin list|add|set|remove|assign|installed|install|uninstall ...
      agentbox backup list|create|restore|delete ... | snapshot list|restore ...
      agentbox tags [rename <stary> <nowy>]
      agentbox --version

    Szczegóły każdej grupy: agentbox <grupa> bez argumentów (np. agentbox project).
    """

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
    private static func standardInputText() throws -> String {
        guard let text = String(data: FileHandle.standardInput.readDataToEndOfFile(), encoding: .utf8) else {
            throw SkillboxError.invalidInput("standardowe wejście nie jest tekstem UTF-8")
        }
        return text
    }

    /// The text behind `--file`: a path, or `-` for standard input.
    private static func readText(_ file: String) throws -> String {
        file == "-" ? try standardInputText() : try String(contentsOf: URL(fileURLWithPath: file), encoding: .utf8)
    }

    private static func requireAllSynced(_ lines: [String], outcomes: [ProjectSyncOutcome]) throws -> [String] {
        let failed = outcomes.filter { $0.state != .synced && $0.state != .upToDate }.count
        guard failed == 0 else { throw PartialFailure(lines: lines, errorDescription: "\(failed) z \(PolishNoun.projectGenitive(outcomes.count)) nie zostało zsynchronizowanych") }
        return lines
    }

    /// Runs one command and returns the lines it produced. Throwing means the command failed;
    /// `PartialFailure` carries the lines of a run that failed only in part.
    public static func run(_ args: [String], service: SkillboxService) async throws -> [String] {
        guard let command = args.first else { return [help] }
        if ["help", "--help", "-h"].contains(command) { return [help] }
        let rest = Array(args.dropFirst())
        switch command {
        case "list":
            return try await service.listSkills().map { "\($0.id)\t\($0.tags.joined(separator: ","))\t\($0.source.kind.rawValue)" }
        case "new" where rest.count >= 1:
            // `--file -` reads standard input, so a skill can be piped in from an editor or another
            // command instead of having to exist as a file first.
            let content = try option("--file", in: args).map(readText) ?? "Opisz tutaj, co skill ma robić.\n"
            let skill = try await service.createSkill(id: rest[0], name: option("--name", in: args) ?? "", description: option("--description", in: args) ?? "", content: content, tags: csv("--tags", in: args))
            return ["Utworzono skill \(skill.id)"]
        case "edit" where rest.count >= 1:
            guard let file = option("--file", in: args) else { throw UsageError("Użycie: agentbox edit <skill> --file plik|-") }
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
                return lines
            }
            return ["Dodano \(try await service.addLocal(path: value, id: id).id)"]
        case "tag":
            guard rest.count >= 2 else { throw UsageError("Użycie: agentbox tag <skill> <tag...>") }
            try await service.setTags(skillID: rest[0], tags: Array(rest.dropFirst()))
            return ["Zapisano tagi"]
        case "tags":
            if rest.isEmpty {
                return try await service.tagSummaries().map { "\($0.name)\tskille: \($0.skills)\tserwery: \($0.servers)\tdokumenty: \($0.docs)\tmiejsca: \($0.places)" }
            }
            guard rest.count == 3, rest[0] == "rename" else { throw UsageError("Użycie: agentbox tags [rename <stary> <nowy>]") }
            let changed = try await service.renameTag(rest[1], to: rest[2])
            return ["Zmieniono \(rest[1]) na \(changed.name): skille \(changed.skills), serwery \(changed.servers), dokumenty \(changed.docs), miejsca \(changed.places)"]
        case "update":
            guard let target = rest.first else { throw UsageError("Użycie: agentbox update <skill|--all> [--dry-run]") }
            let plan = try await service.previewSkillUpdates(ids: target == "--all" ? nil : [target])
            if args.contains("--dry-run") { return updatePreviewLines(plan) }
            let updated = try await service.applySkillUpdates(plan.updates)
            let lines = updateLines(SkillUpdateResult(updated: updated, failed: plan.failed, unchanged: plan.unchanged))
            // A skill whose repository could not be reached was not updated; automation must see that.
            guard plan.failed.isEmpty else { throw PartialFailure(lines: lines, errorDescription: "nie udało się zaktualizować \(PolishNoun.skillGenitive(plan.failed.count))") }
            return lines
        case "delete" where rest.count == 1:
            try await service.deleteSkill(skillID: rest[0])
            return ["Usunięto skill \(rest[0])"]
        case "delete" where rest.count > 1:
            try await service.deleteSkills(skillIDs: rest)
            return ["Usunięto skille: \(rest.joined(separator: ", "))"]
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
                    + drifted.map { "  \($0.skillID)\t\($0.tool.rawValue)\t\($0.path)\($0.isGitBacked ? "\t(z Git — zmień repozytorium źródłowe)" : "")" }
                    + ["Dodaj --yes, aby zastąpić kopie w bibliotece wersjami z Tego Maca."]
            }
            let adopted = try await service.adoptSkillChanges(drifted.filter { !$0.isGitBacked })
            return ["Przejęto zmiany: \(adopted.map(\.id).joined(separator: ", "))"]
        case "tools":
            if rest.first == "set", rest.count >= 2 {
                try await service.setEnabledTools(try rest[1].split(separator: ",").map { try tool(String($0)) })
            } else if !rest.isEmpty { throw UsageError("Użycie: agentbox tools [set claude,codex]") }
            let enabled = try await service.enabledTools()
            return Tool.allCases.map { "\(enabled.contains($0) ? "✓" : "–") \($0.rawValue)" }
        case "project": return try await project(rest, service: service, args: args)
        case "sync": return try await sync(rest, service: service, args: args)
        case "refresh": return try await refresh(service: service)
        case "mcp": return try await mcp(rest, service: service, args: args)
        case "docs": return try await docs(rest, service: service, args: args)
        case "plugin", "plugins": return try await plugin(rest, service: service, args: args)
        case "backup": return try await backup(rest, service: service, args: args)
        case "snapshot": return try await snapshot(rest, service: service, args: args)
        default: throw UsageError("Nieznana komenda: \(command)\n\n" + help)
        }
    }

    private static func project(_ rest: [String], service: SkillboxService, args: [String]) async throws -> [String] {
        guard let action = rest.first else { throw UsageError(projectUsage) }
        switch action {
        case "list":
            return try await service.listProjects().map { "\($0.name)\t\($0.path)\t\($0.tools.map(\.rawValue).joined(separator: ","))" }
        case "explain" where rest.count >= 2:
            guard let project = try await service.listProjects().first(where: { $0.name == rest[1] }) else { throw SkillboxError.projectNotFound(rest[1]) }
            let report = try await service.projectConfiguration(projectID: project.id)
            return ["Konfiguracja Agentbox: \(project.name)"] + report.problems.map { "✗ \($0)" } + report.items.flatMap { item in
                ["\(item.kind): \(item.name) — \(item.state)", "  \(item.reason)"] + item.paths.map { "  \($0)" }
            } + report.globalSkills.map { "Globalny wybór Agentbox (bez sprawdzania stanu): \($0)" }
        case "status":
            let projects = try await service.listProjects()
            let names = Dictionary(uniqueKeysWithValues: projects.map { ($0.id, $0.name) })
            return try await service.projectStatuses().map { status in
                let name = names[status.projectID] ?? status.projectID.uuidString
                switch status.state {
                case .synced: return "✓ \(name)\taktualny"
                case .pending(let added, let outdated, let removed): return "● \(name)\t+\(added) ~\(outdated) -\(removed)"
                case .blocked(let reason): return "✗ \(name)\tzablokowany: \(reason)"
                case .missing: return "? \(name)\tbrak folderu projektu"
                }
            }
        case "add" where rest.count >= 3:
            let tools = try await Self.tools(in: args, service: service)
            // `--defaults` starts from the template the window offers first; without it the project
            // starts empty, as it always has from the terminal.
            guard args.contains("--defaults") else {
                return ["Dodano projekt \(try await service.addProject(name: rest[1], path: rest[2], tools: tools).name)"]
            }
            var selection = try await service.projectDefaults()
            if option("--tools", in: args) != nil || selection.tools.isEmpty { selection.tools = tools }
            let added = try await service.addProject(Project(name: rest[1], path: rest[2]), selection: selection)
            return ["Dodano projekt \(added.name) z domyślnymi ustawieniami"]
        // The project editor: only what the command names changes. A project following its folder
        // can still be renamed or moved, but its attachments belong to the folder.
        case "set" where rest.count >= 2:
            guard var project = try await service.storedProjects().first(where: { $0.name == rest[1] }) else { throw SkillboxError.projectNotFound(rest[1]) }
            var selection = try await service.storedSelection(for: .project(project.id))
            let namesSelection = try await applySelectionOptions(args, to: &selection, service: service)
            let gitignore = try onOff("--gitignore", in: args)
            if project.overridesRoot != true, let root = try await service.projectRoots().first(where: { $0.id == project.rootID }), namesSelection || gitignore != nil {
                throw SkillboxError.invalidInput("projekt \(project.name) korzysta z ustawień folderu \(root.name) — zmień je dla całego folderu: agentbox project root-set \(root.name) …, albo nadaj projektowi własne: agentbox project own \(project.name)")
            }
            if let name = option("--name", in: args) { project.name = name }
            if let path = option("--path", in: args) { project.path = URL(fileURLWithPath: path).standardizedFileURL.path }
            if let gitignore { project.manageGitignore = gitignore }
            try await service.updateProject(project, selection: selection)
            return ["Zapisano projekt \(project.name) — sprawdź podgląd: agentbox sync project \(project.name) --dry-run"]
        // „Ustawienia: Własne” in the inspector.
        case "own" where rest.count >= 2:
            let project = try await resolve(rest[1], service: service)
            try await service.useOwnSettings(projectID: project.id)
            return ["\(project.name) ma teraz własne ustawienia — zaczyna od tego, co dziedziczył z folderu. Zmieniaj je: agentbox project set \(project.name) …"]
        // „Ustawienia: Z folderu”. The project's own choice is dropped, so it asks first, like the window.
        case "follow" where rest.count >= 2:
            var projects: [Project] = []
            for name in rest.dropFirst() where !name.hasPrefix("--") { projects.append(try await resolve(name, service: service)) }
            guard args.contains("--yes") else {
                return ["Przełączenie na ustawienia folderu usunie własne ustawienia: \(projects.map(\.name).joined(separator: ", "))", "Dodaj --yes, aby przełączyć."]
            }
            try await service.followRoot(projectIDs: projects.map(\.id))
            return ["Przełączono na ustawienia folderu: \(projects.map(\.name).joined(separator: ", ")) — uruchom agentbox sync all, żeby zapisać zmiany w plikach"]
        case "defaults":
            var selection = try await service.projectDefaults()
            guard try await applySelectionOptions(args, to: &selection, service: service) else { return try await describe(selection, service: service) }
            try await service.setProjectDefaults(selection)
            return ["Zapisano domyślne ustawienia nowych projektów; istniejące zostają bez zmian"] + (try await describe(selection, service: service))
        case "root-set" where rest.count >= 2:
            guard var root = try await service.projectRoots().first(where: { $0.name == rest[1] }) else { throw SkillboxError.projectNotFound("folder \(rest[1])") }
            var selection = try await service.storedSelection(for: .root(root.id))
            _ = try await applySelectionOptions(args, to: &selection, service: service)
            if let name = option("--name", in: args) { root.name = name }
            if let gitignore = try onOff("--gitignore", in: args) { root.manageGitignore = gitignore }
            if let watch = try onOff("--watch", in: args) { root.watchesNewFolders = watch }
            try await service.updateProjectRoot(root, selection: selection)
            let followers = try await service.storedProjects().filter { $0.rootID == root.id && $0.overridesRoot != true }.count
            return ["Zapisano ustawienia folderu \(root.name) (\(PolishNoun.project(followers)) na wspólnych ustawieniach) — sprawdź podgląd: agentbox sync all --dry-run"]
        case "root-remove" where rest.count >= 2:
            guard let root = try await service.projectRoots().first(where: { $0.name == rest[1] }) else { throw SkillboxError.projectNotFound("folder \(rest[1])") }
            try await service.deleteProjectRoot(id: root.id)
            return ["Usunięto wspólne ustawienia folderu \(root.name); projekty zachowały to, co dziedziczyły"]
        case "add-tool" where rest.count >= 2:
            let added = try await Self.tools(in: ["--tools", rest[1]], service: service)
            var lines: [String] = []
            for tool in added {
                let changed = try await service.addToolEverywhere(tool)
                lines.append("Dodano \(tool.rawValue): \(changed.folders) folderów, \(changed.projects) projektów z własnymi ustawieniami")
            }
            return lines + ["Pliki powstaną przy synchronizacji — sprawdź podgląd: agentbox sync all --dry-run"]
        case "adopt" where rest.count >= 2:
            let project = try await resolve(rest[1], service: service)
            let candidates = try await service.adoptableSkills(projectID: project.id)
            guard !candidates.isEmpty else { return ["Brak skilli do przejęcia w \(project.name)"] }
            guard args.contains("--yes") else {
                return ["Znaleziono \(PolishNoun.skill(candidates.count)) do przejęcia:"] + candidates.map { "  \($0.suggestedID)\t\($0.path)" } + ["Dodaj --yes, aby skopiować je do biblioteki."]
            }
            let adopted = try await service.adoptSkills(candidates)
            return ["Przejęto \(adopted.count): \(adopted.map(\.id).joined(separator: ", "))"]
        // The other half of adoption: skills the library already manages, changed inside the
        // project since it was last synchronized. Kept as its own verb because it overwrites the
        // library copy, while `adopt` only ever adds something new to it.
        case "adopt-changes" where rest.count >= 2:
            let project = try await resolve(rest[1], service: service)
            let drifted = try await service.driftedSkills(projectID: project.id)
            guard !drifted.isEmpty else { return ["Żaden zarządzany skill nie zmienił się w \(project.name)"] }
            guard args.contains("--yes") else {
                return ["Zmienione w \(project.name): \(drifted.count)"]
                    + drifted.map { "  \($0.skillID)\t\($0.tool.rawValue)\($0.isGitBacked ? "\t(z Git — zmień repozytorium źródłowe)" : "")" }
                    + ["Dodaj --yes, aby zastąpić kopie w bibliotece wersjami z projektu."]
            }
            let adopted = try await service.adoptSkillChanges(drifted.filter { !$0.isGitBacked })
            return ["Przejęto zmiany: \(adopted.map(\.id).joined(separator: ", "))"]
        case "unsync" where rest.count >= 2:
            let project = try await resolve(rest[1], service: service)
            let removed = try await service.unsyncProject(id: project.id)
            return ["Usunięto z \(project.name): \(PolishNoun.item(removed.count))"] + removed.map { "  \($0)" }
        case "remove" where rest.count >= 2:
            let project = try await resolve(rest[1], service: service)
            var lines: [String] = []
            if args.contains("--clean") {
                let removed = try await service.unsyncProject(id: project.id)
                lines.append("Usunięto z folderu projektu: \(PolishNoun.item(removed.count))")
            }
            try await service.deleteProject(id: project.id)
            lines.append("Usunięto projekt \(project.name) z Agentbox" + (args.contains("--clean") ? "" : "; pliki w jego folderze zostały bez zmian"))
            return lines
        case "remove-missing":
            guard args.contains("--yes") else {
                let missing = try await service.projectsWithoutFolder()
                guard !missing.isEmpty else { return ["Wszystkie foldery projektów istnieją."] }
                return ["Projekty bez folderu:"] + missing.map { "  \($0.name)\t\($0.path)" } + ["Dodaj --yes, aby usunąć je z Agentbox; dysk zostaje bez zmian."]
            }
            let removed = try await service.deleteMissingProjects()
            return removed.isEmpty ? ["Wszystkie foldery projektów istnieją; nic nie usunięto."] : ["Usunięto z Agentbox projekty bez folderu: \(removed.map(\.name).joined(separator: ", "))"]
        case "root-add" where rest.count >= 3:
            let tools = try await Self.tools(in: args, service: service)
            let folderURL = URL(fileURLWithPath: rest[2]).standardizedFileURL
            // `--folders` picks subfolders by name; without it nothing is added yet and the folder's
            // own scan proposes everything it holds.
            let picked = csv("--folders", in: args).map { folderURL.appending(path: $0).path }
            let root = ProjectRoot(name: rest[1], path: folderURL.path, manageGitignore: args.contains("--gitignore"), watchesNewFolders: !args.contains("--no-watch"))
            let selection = AttachmentSelection(tools: tools, skillIDs: csv("--skills", in: args), skillTags: csv("--tags", in: args))
            let stored = try await service.addProjectRoot(root, folders: picked, selection: selection)
            return ["Dodano folder nadrzędny \(stored.name) (\(PolishNoun.project(picked.count)))"]
        case "root-adopt" where rest.count >= 3:
            // Existing projects in the folder join it; --keep-own names the ones that stay on their
            // own settings instead of the folder's.
            let folderURL = URL(fileURLWithPath: rest[2]).standardizedFileURL
            // Compared after symlinks are resolved: a project added through a link is still inside.
            let resolvedFolder = folderURL.resolvingSymlinksInPath().path
            let inside = try await service.storedProjects().filter { URL(fileURLWithPath: $0.path).standardizedFileURL.resolvingSymlinksInPath().deletingLastPathComponent().path == resolvedFolder }
            guard !inside.isEmpty else { throw SkillboxError.projectNotFound("brak projektów w \(folderURL.path)") }
            let keepOwn = Set(csv("--keep-own", in: args))
            let owners = inside.filter { keepOwn.contains($0.name) }.map(\.id)
            let followers = inside.filter { !keepOwn.contains($0.name) }.map(\.id)
            let tools = try await Self.tools(in: args, service: service, default: [])
            let root = ProjectRoot(name: rest[1], path: folderURL.path, manageGitignore: args.contains("--gitignore"), watchesNewFolders: !args.contains("--no-watch"))
            // Without --tools the folder starts from the union of what its projects use today, so
            // adopting them never silently drops a client one of them was configured for.
            // The selection itself, not `listProjects()`: that one hides clients switched off in the
            // settings, and the folder would lose them for good.
            var existing: [Tool] = []
            for project in inside { existing += try await service.selection(for: .project(project.id)).tools }
            let selection = AttachmentSelection(tools: tools.isEmpty ? Array(Set(existing)).sorted { $0.rawValue < $1.rawValue } : tools,
                                                skillIDs: csv("--skills", in: args), skillTags: csv("--tags", in: args))
            let stored = try await service.adoptProjectsIntoRoot(root, following: followers, keepingOwnSettings: owners, selection: selection)
            return ["Utworzono folder nadrzędny \(stored.name): \(PolishNoun.project(followers.count)) na wspólnych ustawieniach, \(owners.count) z własnymi"]
        case "roots":
            let roots = try await service.projectRoots()
            guard !roots.isEmpty else { return ["Brak folderów nadrzędnych."] }
            let projects = try await service.storedProjects()
            return roots.map { root in
                let count = projects.filter { $0.rootID == root.id }.count
                let watching = root.watchesNewFolders ? "wykrywa nowe" : "bez wykrywania"
                return "\(root.name)\t\(root.path)\t\(PolishNoun.project(count))\t\(watching)\t\(root.tools.map(\.rawValue).joined(separator: ","))"
            }
        case "scan":
            let found = try await detected(rest, service: service, args: args)
            guard !found.isEmpty else { return ["Brak nowych podfolderów."] }
            return ["Nowe podfoldery: \(found.count)"] + found.map { "  \($0.rootName)\t\($0.path)" }
        case "adopt-new":
            let found = try await detected(rest, service: service, args: args)
            guard !found.isEmpty else { return ["Brak nowych podfolderów."] }
            guard args.contains("--yes") else {
                return ["Znaleziono \(found.count) nowych podfolderów:"] + found.map { "  \($0.rootName)\t\($0.path)" }
                    + ["Dodaj --yes, aby dodać je jako projekty (--sync synchronizuje je od razu)."]
            }
            let added = try await service.addDetectedFolders(found)
            var output = ["Dodano \(PolishNoun.project(added.count)): \(added.map(\.name).joined(separator: ", "))"]
            if args.contains("--sync") {
                for project in added {
                    let preview = try await service.syncProjectTransaction(projectID: project.id)
                    output.append("Zsynchronizowano \(project.name)")
                    output += Self.lines(for: preview)
                }
            }
            return output
        case "ignore-new":
            let found = try await detected(rest, service: service, args: args)
            guard !found.isEmpty else { return ["Brak nowych podfolderów."] }
            try await service.ignoreDetectedFolders(found)
            return ["Pominięto \(PolishNoun.subfolder(found.count)). Wróć do nich przez agentbox project unignore <folder>."]
        case "unignore" where rest.count >= 2:
            guard let root = try await service.projectRoots().first(where: { $0.name == rest[1] }) else { throw SkillboxError.projectNotFound(rest[1]) }
            try await service.clearIgnoredFolders(rootID: root.id)
            return ["Wyczyszczono listę pominiętych podfolderów w \(root.name)"]
        default: throw UsageError(projectUsage)
        }
    }

    static let selectionUsage = "[--tools t] [--skills a,b] [--tags x] [--exclude a,b] [--servers a,b] [--server-tags x] [--docs a,b] [--doc-tags x] [--plugins a,b]"

    /// The attachment picker of the window as options. Only what is named changes; an empty value
    /// (`--skills ""`) clears that part. Every name is checked before anything is written, so a typo
    /// changes nothing. Returns whether any option was named.
    private static func applySelectionOptions(_ args: [String], to selection: inout AttachmentSelection, service: SkillboxService) async throws -> Bool {
        var named = false
        if option("--tools", in: args) != nil {
            let tools = try await Self.tools(in: args, service: service)
            guard !tools.isEmpty else { throw SkillboxError.invalidInput("--tools musi wskazać co najmniej jedno narzędzie") }
            selection.tools = tools; named = true
        }
        let skills = try await service.listSkills().map(\.id)
        if option("--skills", in: args) != nil {
            let ids = csv("--skills", in: args)
            try SkillboxService.requireKnown(ids, among: skills, kind: "skille")
            selection.skillIDs = ids
            selection.excludedSkillIDs.removeAll { ids.contains($0) }
            named = true
        }
        if option("--tags", in: args) != nil { selection.skillTags = csv("--tags", in: args); named = true }
        if option("--exclude", in: args) != nil {
            let ids = csv("--exclude", in: args)
            try SkillboxService.requireKnown(ids, among: skills, kind: "skille")
            selection.excludedSkillIDs = ids; named = true
        }
        if option("--servers", in: args) != nil {
            let servers = try await service.mcpConfiguration().servers
            let names = Set(csv("--servers", in: args))
            let unknown = names.subtracting(servers.map(\.name))
            guard unknown.isEmpty else { throw SkillboxError.mcpConflict("nieznane serwery MCP: \(unknown.sorted().joined(separator: ", ")) — nic nie zmieniono") }
            selection.serverIDs = servers.filter { names.contains($0.name) }.map(\.id); named = true
        }
        if option("--server-tags", in: args) != nil { selection.serverTags = csv("--server-tags", in: args); named = true }
        if option("--docs", in: args) != nil {
            let ids = csv("--docs", in: args)
            try SkillboxService.requireKnown(ids, among: try await service.docsConfiguration().docs.map(\.id), kind: "dokumenty")
            selection.docIDs = ids; named = true
        }
        if option("--doc-tags", in: args) != nil { selection.docTags = csv("--doc-tags", in: args); named = true }
        if option("--plugins", in: args) != nil {
            var ids: [UUID] = []
            for name in csv("--plugins", in: args) { ids.append(try await resolvePlugin(name, service: service).id) }
            selection.claudePluginIDs = ids; named = true
        }
        return named
    }

    /// A selection as the picker shows it, with names instead of ids.
    private static func describe(_ selection: AttachmentSelection, service: SkillboxService) async throws -> [String] {
        let servers = Dictionary(uniqueKeysWithValues: try await service.mcpConfiguration().servers.map { ($0.id, $0.name) })
        let plugins = Dictionary(uniqueKeysWithValues: try await service.libraryClaudePlugins().map { ($0.id, $0.name) })
        let list: ([String]) -> String = { $0.isEmpty ? "—" : $0.joined(separator: ", ") }
        return [
            "narzędzia\t\(list(selection.tools.map(\.rawValue)))",
            "skille\t\(list(selection.skillIDs))",
            "tagi skilli\t\(list(selection.skillTags))",
            "wykluczone\t\(list(selection.excludedSkillIDs))",
            "serwery MCP\t\(list(selection.serverIDs.map { servers[$0] ?? $0.uuidString }))",
            "tagi serwerów\t\(list(selection.serverTags))",
            "dokumenty\t\(list(selection.docIDs))",
            "tagi dokumentów\t\(list(selection.docTags))",
            "pluginy\t\(list((selection.claudePluginIDs ?? []).map { plugins[$0] ?? $0.uuidString }))"
        ]
    }

    private static func onOff(_ name: String, in args: [String]) throws -> Bool? {
        switch option(name, in: args) {
        case nil: return nil
        case "on": return true
        case "off": return false
        case let value?: throw UsageError("\(name) przyjmuje on albo off, nie \(value)")
        }
    }

    /// New subfolders, optionally narrowed to one parent folder with `--root <nazwa>`.
    private static func detected(_ rest: [String], service: SkillboxService, args: [String]) async throws -> [DetectedProjectFolder] {
        let found = try await service.scanProjectRoots()
        guard let name = option("--root", in: args) else { return found }
        guard let root = try await service.projectRoots().first(where: { $0.name == name }) else { throw SkillboxError.projectNotFound(name) }
        return found.filter { $0.rootID == root.id }
    }

    private static let projectUsage = "Użycie: agentbox project add <nazwa> <folder> [--tools claude,codex,opencode,vibe] [--defaults] | set <nazwa> [--name x] [--path folder] [--gitignore on|off] \(selectionUsage) | own <nazwa> | follow <nazwa...> [--yes] | defaults \(selectionUsage) | root-set <folder> [--name x] [--gitignore on|off] [--watch on|off] \(selectionUsage) | root-remove <folder> | add-tool <narzędzie> | list | status | explain <nazwa> | adopt <nazwa> [--yes] | adopt-changes <nazwa> [--yes] | unsync <nazwa> | remove <nazwa> [--clean] | remove-missing [--yes] | root-adopt <nazwa> <folder> [--skills a,b] [--tags x] [--keep-own projekt] | root-add <nazwa> <folder> [--tools t] [--skills a,b] [--tags x] [--folders alpha,beta] [--no-watch] | roots | scan [--root nazwa] | adopt-new [--root nazwa] [--yes] [--sync] | ignore-new [--root nazwa] | unignore <folder>"

    private static func sync(_ rest: [String], service: SkillboxService, args: [String]) async throws -> [String] {
        guard let mode = rest.first else { throw UsageError(syncUsage) }
        let dry = args.contains("--dry-run")
        switch mode {
        case "project" where rest.count >= 2:
            let project = try await resolve(rest[1], service: service)
            let preview = dry ? try await service.previewProjectSync(projectID: project.id) : try await service.syncProjectTransaction(projectID: project.id)
            return Self.lines(for: preview)
        case "global":
            let ids = csv("--skills", in: args), tags = csv("--tags", in: args)
            let docIDs = csv("--docs", in: args), docTags = csv("--doc-tags", in: args), noDoc = args.contains("--no-doc")
            let excluded = option("--exclude", in: args).map { _ in csv("--exclude", in: args) }
            let namesSkills = !ids.isEmpty || !tags.isEmpty
            let namesDoc = !docIDs.isEmpty || !docTags.isEmpty || noDoc
            // The selection is replaced, so a mistyped id must stop it — like `mcp assign`.
            try SkillboxService.requireKnown(ids + (excluded ?? []), among: try await service.listSkills().map(\.id), kind: "skille")
            try SkillboxService.requireKnown(docIDs, among: try await service.docsConfiguration().docs.map(\.id), kind: "dokumenty")
            var draft: AttachmentSelection?
            if namesSkills || namesDoc || excluded != nil || option("--tools", in: args) != nil {
                // Only what the command names changes. A fresh selection dropped the exclusions
                // made in the app; a skill named here explicitly is no longer excluded.
                var selection = try await service.storedSelection(for: .global)
                if namesSkills || option("--tools", in: args) != nil || selection.tools.isEmpty {
                    selection.tools = try await Self.tools(in: args, service: service)
                }
                if namesSkills {
                    selection.skillIDs = ids
                    selection.skillTags = tags
                    selection.excludedSkillIDs.removeAll { ids.contains($0) }
                }
                if let excluded { selection.excludedSkillIDs = excluded }
                if namesDoc {
                    selection.docIDs = noDoc ? [] : docIDs
                    selection.docTags = noDoc ? [] : docTags
                }
                draft = selection
            }
            // The document plan comes first: once the sync has run, it would only say "bez zmian".
            let docs = try await service.previewGlobalDocs(selection: draft)
            let previews: [SkillSyncPreview]
            var drifted: [String] = []
            if dry {
                // Synchronizing overwrites these copies; the preview is where that has to show.
                drifted = try await service.driftedGlobalSkills().map { "! \($0.tool.rawValue): \($0.skillID) zmieniony w \($0.path) — sync go nadpisze; agentbox global adopt-changes przejmie zmianę do biblioteki" }
                // A preview writes nothing, the selection included.
                previews = try await service.previewGlobalSync(selection: draft)
            } else {
                if let draft { try await service.setSelection(draft, for: .global) }
                previews = try await service.syncGlobalSelection()
            }
            guard !previews.isEmpty || !docs.isEmpty else { return ["Nie wybrano narzędzi dla synchronizacji globalnej"] }
            return previews.map { "\($0.tool.rawValue): +\($0.added.count) ~\($0.updated.count) -\($0.removed.count) → \($0.target)" }
                + docs.map { "\($0.tool.rawValue) dokument: \(Self.docState($0)) → \($0.file)" } + drifted
        case "all":
            let missing = try await service.projectsWithoutFolder().map { "? \($0.name) — brak folderu, pominięto" }
            guard !dry else {
                return try await service.previewAllProjectsSync().flatMap { ["\($0.project.name):"] + Self.lines(for: $0.preview) } + missing
            }
            let outcomes = try await service.syncAllProjectsTransactions()
            let lines = missing + outcomes.map { outcome in
                switch outcome.state {
                case .synced: return "✓ \(outcome.plan.project.name)"
                case .upToDate: return "= \(outcome.plan.project.name) — bez zmian"
                case .failed(let reason): return "✗ \(outcome.plan.project.name) — cofnięto: \(reason)"
                case .skipped: return "– \(outcome.plan.project.name) — pominięto po wcześniejszym błędzie"
                }
            }
            return try requireAllSynced(lines, outcomes: outcomes)
        default: throw UsageError(syncUsage)
        }
    }

    /// One line per skill, so a repository that could not be reached names its skills instead of
    /// disappearing into a count.
    private static func updateLines(_ result: SkillUpdateResult) -> [String] {
        result.updated.map { "Zaktualizowano \($0.id)" } + result.unchanged.map { "Bez zmian: \($0)" } + result.failed.map { "✗ \($0.id) — \($0.reason)" }
    }

    private static func updatePreviewLines(_ plan: SkillUpdatePlan) -> [String] {
        var lines = ["Podgląd aktualizacji — nic nie zapisano. Treść plików może zawierać prywatne dane."]
        for update in plan.updates {
            lines.append("\(update.skill.name) → \(update.revision ?? "wersja lokalna")")
            lines.append("Projekty: \(update.usage.projects.joined(separator: ", "))")
            for change in update.changes {
                lines.append("  \(change.kind): \(change.path) \(change.note)")
                if change.oldText != nil || change.newText != nil {
                    lines += TextDiff.lines(old: change.oldText ?? "", new: change.newText ?? "").map { line in
                        (line.kind == .added ? "+ " : line.kind == .removed ? "- " : "  ") + line.text
                    }
                }
            }
        }
        return lines + plan.unchanged.map { "Bez zmian: \($0)" } + plan.failed.map { "✗ \($0.id): \($0.reason)" }
    }

    private static let syncUsage = "Użycie: agentbox sync project <nazwa> [--dry-run] | global [--skills a,b] [--tags x] [--exclude a,b] [--docs id | --doc-tags x | --no-doc] [--tools claude,codex] [--dry-run] | all [--dry-run]"

    private static func docState(_ preview: GlobalDocPreview) -> String {
        if let added = preview.added.first { return "+\(added)" + (preview.removed.first.map { " (zamiast \($0))" } ?? "") }
        if let removed = preview.removed.first { return "-\(removed)" }
        if preview.updated { return "~\(preview.docID ?? "")" }
        return "bez zmian"
    }

    private static func refresh(service: SkillboxService) async throws -> [String] {
        var lines = ["1/3 Sprawdzanie aktualizacji skilli…"]
        let plan = try await service.previewSkillUpdates()
        // Every failed skill is named: one repository that moved its folders fails several at once.
        guard plan.failed.isEmpty else {
            throw PartialFailure(lines: lines + plan.failed.map { "✗ \($0.id) — \($0.reason)" }, errorDescription: "nie udało się sprawdzić \(PolishNoun.skillGenitive(plan.failed.count)) — nic nie zmieniono")
        }
        lines.append("2/3 Pełny backup przed aktualizacją i przyjęcie sprawdzonych wersji…")
        let updated = try await service.applySkillUpdates(plan.updates)
        let updates = updated.map(\.id)
        let backupName: String
        if updated.isEmpty { backupName = try await service.createFullBackup(applicationVersion: "CLI").name }
        else {
            guard let backup = try await service.fullBackups().first(where: { $0.problem == nil }) else { throw SkillboxError.commandFailed("Brak pełnego backupu po aktualizacji") }
            backupName = backup.name
        }
        lines += updateLines(SkillUpdateResult(updated: updated, unchanged: plan.unchanged))
        lines.append("Utworzono \(backupName)")
        lines.append("3/3 Synchronizacja projektów…")
        let outcomes = try await service.syncAllProjectsTransactions()
        lines += try await service.projectsWithoutFolder().map { "? \($0.name) — brak folderu, pominięto" }
        for outcome in outcomes {
            switch outcome.state {
            case .synced: lines.append("✓ \(outcome.plan.project.name)")
            case .upToDate: lines.append("= \(outcome.plan.project.name) — bez zmian")
            case .failed(let reason): lines.append("✗ \(outcome.plan.project.name) — cofnięto: \(reason)")
            case .skipped: lines.append("– \(outcome.plan.project.name) — pominięto")
            }
        }
        return try requireAllSynced(lines + summary(updates: updates, backupName: backupName, outcomes: outcomes), outcomes: outcomes)
    }

    /// A closing block for `refresh`. The per-project lines above scroll away on a long run, and a
    /// rolled-back or skipped project was reported only there — so the run could end looking fine
    /// while a project had actually failed. The summary names those projects explicitly.
    static func summary(updates: [String], backupName: String, outcomes: [ProjectSyncOutcome]) -> [String] {
        let synced = outcomes.filter { $0.state == .synced }
        let upToDate = outcomes.filter { $0.state == .upToDate }
        let failed = outcomes.filter { if case .failed = $0.state { return true } else { return false } }
        let skipped = outcomes.filter { $0.state == .skipped }
        var counts = ["✓ \(synced.count) zsynchronizowano", "= \(upToDate.count) bez zmian"]
        if !failed.isEmpty { counts.append("✗ \(failed.count) cofnięto") }
        if !skipped.isEmpty { counts.append("– \(skipped.count) pominięto") }
        var lines = [
            String(repeating: "─", count: 52),
            "PODSUMOWANIE",
            "  Skille          \(updates.isEmpty ? "bez aktualizacji" : "zaktualizowano \(updates.count): \(updates.joined(separator: ", "))")",
            "  Backup lokalny  \(backupName)",
            "  Projekty        \(outcomes.count) — \(counts.joined(separator: ", "))"
        ]
        if !failed.isEmpty {
            lines.append("  Wymaga uwagi:")
            for outcome in failed {
                if case .failed(let reason) = outcome.state { lines.append("    ✗ \(outcome.plan.project.name) — \(reason)") }
            }
            for outcome in skipped { lines.append("    – \(outcome.plan.project.name) — nie próbowano po błędzie") }
        }
        return lines
    }

    private static func mcp(_ rest: [String], service: SkillboxService, args: [String]) async throws -> [String] {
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

    private static let mcpUsage = "Użycie: agentbox mcp list | server add <name> --url URL|--command CMD [--args a,b] [--env K=V] [--headers K=V] [--tags x,y] | server remove <name> | server enable|disable <name> | server duplicate <name> <nowa> | server tag <name> <tag...> | server edit <name> --file plik|- [--name nowa] | import <plik|-> [--servers a,b] [--yes] | export [<name>] (wartości wprost, łącznie z tokenami) | usage <name> | assign <project> --servers a,b [--tags x,y] | preview <project> | sync <project> | global list <projekt|folder> [--folder] | global disable <projekt|folder> <tool> <serwer> [--folder] | global enable <projekt|folder> <tool> <serwer> [--folder] | global defaults [add|remove <tool> <serwer>]"

    /// `agentbox mcp global ...` — the per-project opt-out for MCP servers a tool already considers
    /// global (Codex's `~/.codex/config.toml`, shared with the ChatGPT desktop app; Claude Code's
    /// user scope). Agentbox only reads those files; disabling one writes a small override into the
    /// project instead of touching the global file itself.
    ///
    /// `--folder` addresses a parent folder's shared settings instead of a single project, which is
    /// the only way to reach a project that inherits from one — its own record holds no MCP
    /// selection to change.
    private static func mcpGlobal(_ rest: [String], service: SkillboxService, args: [String]) async throws -> [String] {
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
    private static func mcpGlobalDefaults(_ rest: [String], service: SkillboxService) async throws -> [String] {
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
    private static func resolveGlobalTarget(_ name: String, folder: Bool, service: SkillboxService) async throws -> (id: UUID, name: String, tools: [Tool], isFolder: Bool) {
        guard folder else {
            let project = try await resolve(name, service: service)
            return (project.id, project.name, project.tools, false)
        }
        guard let root = try await service.projectRoots().first(where: { $0.name == name }) else { throw SkillboxError.projectNotFound("folder \(name)") }
        return (root.id, root.name, root.tools, true)
    }

    /// `--tools`, defaulting to the clients this Mac uses. A misspelt name used to be dropped
    /// silently, and naming a switched-off client would save a choice no sync acts on.
    private static func tools(in args: [String], service: SkillboxService, default fallback: [Tool]? = nil) async throws -> [Tool] {
        let enabled = try await service.enabledTools()
        guard let raw = option("--tools", in: args) else { return fallback ?? enabled }
        let parsed = try raw.split(separator: ",").map { try tool(String($0)) }
        if let off = parsed.first(where: { !enabled.contains($0) }) {
            throw SkillboxError.commandFailed("\(off.rawValue) jest wyłączone w ustawieniach — włącz je: agentbox tools set \((enabled + [off]).map(\.rawValue).joined(separator: ","))")
        }
        return parsed
    }

    private static func tool(_ raw: String) throws -> Tool {
        guard let tool = Tool(rawValue: raw) else { throw SkillboxError.invalidInput("nieznane narzędzie \(raw) — użyj claude, codex, opencode albo vibe") }
        return tool
    }

    private static func docs(_ rest: [String], service: SkillboxService, args: [String]) async throws -> [String] {
        guard let action = rest.first else { throw UsageError(docsUsage) }
        switch action {
        case "list":
            let config = try await service.docsConfiguration()
            return config.docs.sorted { $0.name < $1.name }.map { "\($0.id)\t\($0.tags.joined(separator: ","))\t\($0.content.count) znaków" }
        case "new" where rest.count >= 2:
            let content = try option("--file", in: args).map(readText) ?? ""
            let doc = try await service.createDoc(id: rest[1], name: option("--name", in: args) ?? "", tags: csv("--tags", in: args), content: content)
            return ["Utworzono dokument \(doc.id)"]
        case "edit" where rest.count >= 2:
            guard let doc = try await service.docsConfiguration().docs.first(where: { $0.id == rest[1] }) else { throw SkillboxError.docNotFound(rest[1]) }
            let file = option("--file", in: args), name = option("--name", in: args)
            guard file != nil || name != nil else { throw UsageError(docsUsage) }
            try await service.saveDocContent(docID: doc.id, name: name ?? doc.name, content: try file.map(readText) ?? doc.content)
            return ["Zapisano dokument \(doc.id)"]
        case "usage" where rest.count >= 2:
            let report = try await service.usage(ofDoc: rest[1])
            guard let summary = report.summary else { return ["Dokument \(rest[1]) nie jest przypisany do niczego"] }
            return ["Dokument \(rest[1]) — używany przez: \(summary)"] + report.projects.map { "  \($0)" }
        case "tag" where rest.count >= 3:
            try await service.setDocTags(docID: rest[1], tags: Array(rest.dropFirst(2)))
            return ["Zapisano tagi"]
        case "delete" where rest.count >= 2:
            try await service.deleteDoc(id: rest[1])
            return ["Usunięto dokument \(rest[1])"]
        case "assign" where rest.count >= 2:
            let project = try await resolve(rest[1], service: service)
            try await service.setDocs(projectID: project.id, docIDs: csv("--docs", in: args), tags: csv("--tags", in: args))
            return ["Przypisano dokumenty"]
        case "preview" where rest.count >= 2:
            let project = try await resolve(rest[1], service: service)
            return try await service.previewDocs(projectID: project.id).flatMap { preview -> [String] in
                if preview.leaveAsIs { return ["--- \(preview.file)", "(plik nie jest zarządzany przez Agentbox i nie da się go odczytać jako tekst — zostanie bez zmian)"] }
                return ["--- \(preview.file)", preview.content.isEmpty ? "(plik nie zostanie utworzony)" : preview.content]
            }
        case "sync" where rest.count >= 2:
            let project = try await resolve(rest[1], service: service)
            _ = try await service.syncDocs(projectID: project.id)
            return ["Zsynchronizowano dokumenty"]
        default: throw UsageError(docsUsage)
        }
    }

    private static let docsUsage = "Użycie: agentbox docs list | new <id> [--name x] [--tags a,b] [--file plik|-] | edit <id> [--name x] [--file plik|-] | tag <id> <tag...> | delete <id> | usage <id> | assign <project> --docs a,b [--tags x,y] | preview <project> | sync <project>"

    /// The library half of Claude Code plugins. Installing them is Claude Code's job and already
    /// happens during `sync`/`refresh`; what was missing here is everything that decides *what* gets
    /// installed — so a scripted `agentbox refresh` could apply a selection nobody could make
    /// without opening the app.
    private static func plugin(_ rest: [String], service: SkillboxService, args: [String]) async throws -> [String] {
        guard let action = rest.first else { throw UsageError(pluginUsage) }
        switch action {
        case "list":
            let definitions = try await service.libraryClaudePlugins()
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
        // What Claude Code has installed in the project, whether Agentbox asked for it or not.
        case "installed" where rest.count >= 2:
            let project = try await resolve(rest[1], service: service)
            let installed = try await service.claudePlugins(projectPath: project.path)
            guard !installed.isEmpty else { return ["Brak pluginów Claude w \(project.name)"] }
            return installed.map { "\($0.id)\t\($0.scope.rawValue)\t\($0.enabled ? "włączony" : "wyłączony")" }
        case "install" where rest.count >= 3:
            let project = try await resolve(rest[1], service: service)
            let scope = try pluginScope(option("--scope", in: args))
            try await service.installClaudePlugin(projectPath: project.path, marketplace: option("--marketplace", in: args), plugin: rest[2], scope: scope)
            return ["Zainstalowano \(rest[2]) w \(project.name) (\(scope.rawValue))"]
        case "uninstall" where rest.count >= 3:
            let project = try await resolve(rest[1], service: service)
            guard let installed = try await service.claudePlugins(projectPath: project.path).first(where: { $0.id == rest[2] }) else {
                throw SkillboxError.skillNotFound("plugin \(rest[2]) w \(project.name) — sprawdź: agentbox plugin installed \(project.name)")
            }
            let deselected = try await service.uninstallClaudePlugin(projectPath: project.path, plugin: installed)
            return ["Usunięto plugin \(installed.id) z \(project.name)" + (deselected ? " i wybór z biblioteki, więc synchronizacja go nie przywróci" : "")]
        case "remove" where rest.count >= 2:
            let definition = try await resolvePlugin(rest[1], service: service)
            let usage = try await service.usage(ofPlugin: definition.id)
            try await service.deleteLibraryClaudePlugin(id: definition.id)
            // Claude Code owns what is already installed; Agentbox only stops asking for it.
            return ["Usunięto definicję \(definition.name)"
                + (usage.summary.map { " — była wybrana przez: \($0)" } ?? "")
                + ". Pluginy zainstalowane wcześniej zostają w projektach."]
        case "assign" where rest.count >= 2:
            let project = try await resolve(rest[1], service: service)
            let names = csv("--plugins", in: args)
            var ids: [UUID] = []
            for name in names { ids.append(try await resolvePlugin(name, service: service).id) }
            try await service.setClaudePluginSelection(projectID: project.id, ids: ids)
            return ids.isEmpty
                ? ["Wyczyszczono wybór pluginów dla \(project.name)"]
                : ["Przypisano pluginy do \(project.name): \(names.joined(separator: ", ")) — uruchom `agentbox sync project \(project.name)`, żeby je zainstalować"]
        default: throw UsageError(pluginUsage)
        }
    }

    /// Plugins are addressed by their library name, like documents are by id — a UUID is not
    /// something anyone types.
    private static func resolvePlugin(_ name: String, service: SkillboxService) async throws -> ClaudePluginDefinition {
        let definitions = try await service.libraryClaudePlugins()
        if let match = definitions.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) { return match }
        guard let match = definitions.first(where: { $0.plugin == name }) else {
            throw SkillboxError.skillNotFound("plugin \(name)")
        }
        return match
    }

    private static func pluginScope(_ value: String?) throws -> ClaudePluginScope {
        guard let value else { return .project }
        guard let scope = ClaudePluginScope(rawValue: value) else {
            throw SkillboxError.invalidInput("zakres pluginu to `project` albo `local`: \(value)")
        }
        return scope
    }

    private static let pluginUsage = "Użycie: agentbox plugin list | add <nazwa> <plugin@marketplace> [--marketplace źródło] [--scope project|local] | set <nazwa> [--name x] [--plugin p] [--marketplace m] [--scope project|local] | remove <nazwa> | assign <projekt> --plugins a,b | installed <projekt> | install <projekt> <plugin@marketplace> [--marketplace źródło] [--scope project|local] | uninstall <projekt> <plugin@marketplace>"

    /// Full backups of the library (`Ustawienia → Backup`). Restoring replaces the whole library, so
    /// it asks for `--yes` like every other command that overwrites what is there.
    private static func backup(_ rest: [String], service: SkillboxService, args: [String]) async throws -> [String] {
        switch rest.first {
        case "list":
            let backups = try await service.fullBackups()
            guard !backups.isEmpty else { return ["Brak pełnych backupów."] }
            return backups.map { "\($0.name)\t\($0.createdAt.formatted(date: .numeric, time: .shortened))\t\($0.applicationVersion)\($0.problem.map { "\t✗ \($0)" } ?? "")" }
        case "create":
            return ["Utworzono pełny backup: \(try await service.createFullBackup(applicationVersion: "CLI").name)"]
        case "restore" where rest.count >= 2:
            guard args.contains("--yes") else { return ["Przywrócenie \(rest[1]) zastąpi całą bibliotekę jego zawartością.", "Dodaj --yes, aby przywrócić."] }
            try await service.restoreFullBackup(named: rest[1])
            return ["Przywrócono pełny backup: \(rest[1])"]
        case "delete" where rest.count >= 2:
            try await service.deleteFullBackup(named: rest[1])
            return ["Usunięto pełny backup: \(rest[1])"]
        default: throw UsageError("Użycie: agentbox backup list | create | restore <nazwa> [--yes] | delete <nazwa>")
        }
    }

    /// The recovery snapshots taken before every change to the library's metadata.
    private static func snapshot(_ rest: [String], service: SkillboxService, args: [String]) async throws -> [String] {
        switch rest.first {
        case "list":
            let snapshots = try await service.librarySnapshots()
            guard !snapshots.isEmpty else { return ["Brak snapshotów biblioteki."] }
            return snapshots.map { "\($0.name)\t\($0.date.formatted(date: .numeric, time: .shortened))\t\($0.files.joined(separator: ", "))" }
        case "restore" where rest.count >= 2:
            guard args.contains("--yes") else { return ["Przywrócenie \(rest[1]) zastąpi pliki biblioteki ich wersją z tego snapshotu.", "Dodaj --yes, aby przywrócić."] }
            let files = try await service.restoreLibrarySnapshot(named: rest[1])
            return ["Przywrócono snapshot biblioteki: \(files.joined(separator: ", "))"]
        default: throw UsageError("Użycie: agentbox snapshot list | restore <nazwa> [--yes]")
        }
    }

    private static func resolve(_ name: String, service: SkillboxService) async throws -> Project {
        guard let project = try await service.listProjects().first(where: { $0.name == name }) else { throw SkillboxError.projectNotFound(name) }
        return project
    }

    private static func lines(for preview: ProjectSyncPreview) -> [String] {
        preview.skills.map { "  \($0.tool.rawValue): +\($0.added.count) ~\($0.updated.count) -\($0.removed.count) → \($0.target)" }
            + preview.mcp.map { "  \($0.tool.rawValue) MCP: +\($0.added.count) -\($0.removed.count) → \($0.file)" }
            + preview.docs.map { "  dokument: +\($0.added.count) -\($0.removed.count) → \($0.file)" }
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
