import Foundation

extension AgentboxCommand {
    static func project(_ rest: [String], service: SkillboxService, args: [String]) async throws -> [String] {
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


    /// The attachment picker of the window as options. Only what is named changes; an empty value
    /// (`--skills ""`) clears that part. Every name is checked before anything is written, so a typo
    /// changes nothing. Returns whether any option was named.
    static func applySelectionOptions(_ args: [String], to selection: inout AttachmentSelection, service: SkillboxService) async throws -> Bool {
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
    static func describe(_ selection: AttachmentSelection, service: SkillboxService) async throws -> [String] {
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

    static func onOff(_ name: String, in args: [String]) throws -> Bool? {
        switch option(name, in: args) {
        case nil: return nil
        case "on": return true
        case "off": return false
        case let value?: throw UsageError("\(name) przyjmuje on albo off, nie \(value)")
        }
    }

    /// New subfolders, optionally narrowed to one parent folder with `--root <nazwa>`.
    static func detected(_ rest: [String], service: SkillboxService, args: [String]) async throws -> [DetectedProjectFolder] {
        let found = try await service.scanProjectRoots()
        guard let name = option("--root", in: args) else { return found }
        guard let root = try await service.projectRoots().first(where: { $0.name == name }) else { throw SkillboxError.projectNotFound(name) }
        return found.filter { $0.rootID == root.id }
    }

}
