import Foundation

extension AgentboxCommand {
    static func project(_ rest: [String], service: SkillboxService, args: [String]) async throws -> [String] {
        guard let action = rest.first else { throw UsageError(projectUsage) }
        switch action {
        case "list":
            if wantsJSON(args) { return try json(try await service.listProjects()) }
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
            if wantsJSON(args) {
                struct Row: Encodable { let project: String; let state: String; let added, outdated, removed: Int?; let reason: String? }
                return try json(try await service.projectStatuses().map { status -> Row in
                    let name = names[status.projectID] ?? status.projectID.uuidString
                    switch status.state {
                    case .synced: return Row(project: name, state: "synced", added: nil, outdated: nil, removed: nil, reason: nil)
                    case .pending(let a, let o, let r): return Row(project: name, state: "pending", added: a, outdated: o, removed: r, reason: nil)
                    case .blocked(let reason): return Row(project: name, state: "blocked", added: nil, outdated: nil, removed: nil, reason: reason)
                    case .missing: return Row(project: name, state: "missing", added: nil, outdated: nil, removed: nil, reason: nil)
                    }
                })
            }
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
            return ["Dodano projekt \(try await service.addProject(name: rest[1], path: rest[2]).name)"]
        // The project editor: only what the command names changes. Several project names apply the
        // same change to each of them in one save — the bulk edit the window offers; `--add-…` and
        // `--remove-…` are its ticking and unticking.
        case "set" where rest.count >= 2:
            var names: [String] = []
            for value in rest.dropFirst(1) {
                if value.hasPrefix("--") { break }
                names.append(value)
            }
            guard !names.isEmpty else { throw UsageError(projectUsage) }
            let projects = try await service.storedProjects().filter { names.contains($0.name) }
            if let missing = names.first(where: { name in !projects.contains { $0.name == name } }) { throw SkillboxError.projectNotFound(missing) }
            if names.count > 1, option("--name", in: args) != nil || option("--path", in: args) != nil {
                throw SkillboxError.invalidInput("--name i --path zmieniają jeden projekt — podaj jedną nazwę")
            }
            let gitignore = try onOff("--gitignore", in: args)
            if names.count == 1, var project = projects.first {
                var selection = try await service.selection(for: .project(project.id))
                _ = try await applySelectionOptions(args, to: &selection, service: service)
                if let name = option("--name", in: args) { project.name = name }
                if let path = option("--path", in: args) { project.path = URL(fileURLWithPath: path).standardizedFileURL.path }
                if let gitignore { project.manageGitignore = gitignore }
                try await service.updateProject(project, selection: selection)
                return ["Zapisano projekt \(project.name) — sprawdź podgląd: agentbox sync project \(project.name) --dry-run"]
            }
            let patch = try await selectionPatch(args, service: service)
            let ids = projects.map { $0.id }
            try await service.updateSelections(patch, forProjects: ids, manageGitignore: gitignore)
            return ["Zapisano \(PolishNoun.project(projects.count)): \(projects.map(\.name).joined(separator: ", ")) — sprawdź podgląd: agentbox sync all --dry-run"]
        case "root-set" where rest.count >= 2:
            guard var root = try await service.projectRoots().first(where: { $0.name == rest[1] }) else { throw SkillboxError.projectNotFound("folder \(rest[1])") }
            if let name = option("--name", in: args) { root.name = name }
            if let watch = try onOff("--watch", in: args) { root.watchesNewFolders = watch }
            try await service.updateProjectRoot(root)
            return ["Zapisano folder \(root.name); jego projekty zachowują własne ustawienia"]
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
                    + drifted.map { "  \($0.skillID)\t\($0.tool.rawValue)\($0.isGitBacked ? "\t(z Git — aktualizacja scali tę zmianę ze źródłem)" : "")" }
                    + ["Dodaj --yes, aby zastąpić kopie w bibliotece wersjami z projektu."]
            }
            let adopted = try await service.adoptSkillChanges(drifted)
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
            let plugins = try await service.deleteProject(id: project.id)
            lines.append("Usunięto projekt \(project.name) z Agentbox" + (args.contains("--clean") ? "" : "; pliki w jego folderze zostały bez zmian"))
            return try pluginRemovalLines(plugins, after: lines)
        case "remove-missing":
            guard args.contains("--yes") else {
                let missing = try await service.projectsWithoutFolder()
                guard !missing.isEmpty else { return ["Wszystkie foldery projektów istnieją."] }
                return ["Projekty bez folderu:"] + missing.map { "  \($0.name)\t\($0.path)" } + ["Dodaj --yes, aby usunąć je z Agentbox; dysk zostaje bez zmian."]
            }
            let removed = try await service.deleteMissingProjects()
            return removed.isEmpty ? ["Wszystkie foldery projektów istnieją; nic nie usunięto."] : ["Usunięto z Agentbox projekty bez folderu: \(removed.map(\.name).joined(separator: ", "))"]
        case "root-add" where rest.count >= 3:
            let folderURL = URL(fileURLWithPath: rest[2]).standardizedFileURL
            // `--folders` picks subfolders by name; without it nothing is added yet and the folder's
            // own scan proposes everything it holds.
            let picked = csv("--folders", in: args).map { folderURL.appending(path: $0).path }
            let root = ProjectRoot(name: rest[1], path: folderURL.path, watchesNewFolders: !args.contains("--no-watch"))
            var selection = AttachmentSelection()
            _ = try await applySelectionOptions(args, to: &selection, service: service)
            let stored = try await service.addProjectRoot(root, folders: picked, selection: selection, manageGitignore: try onOff("--gitignore", in: args))
            return ["Dodano folder nadrzędny \(stored.name) (\(PolishNoun.project(picked.count)))"]
        case "roots":
            let roots = try await service.projectRoots()
            guard !roots.isEmpty else { return ["Brak folderów nadrzędnych."] }
            let projects = try await service.storedProjects()
            return roots.map { root in
                let count = projects.filter { $0.rootID == root.id }.count
                let watching = root.watchesNewFolders ? "wykrywa nowe" : "bez wykrywania"
                return "\(root.name)\t\(root.path)\t\(PolishNoun.project(count))\t\(watching)"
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
        let patch = try await selectionPatch(args, service: service)
        selection = patch.applied(to: selection)
        return !patch.isEmpty
    }

    static func selectionPatch(_ args: [String], service: SkillboxService) async throws -> SkillboxService.SelectionPatch {
        var patch = SkillboxService.SelectionPatch()
        for kind in ["skills", "servers", "plugins", "hooks"] {
            let both = Set(csv("--add-\(kind)", in: args)).intersection(csv("--remove-\(kind)", in: args))
            guard both.isEmpty else { throw UsageError("--add-\(kind) i --remove-\(kind) podają to samo: \(both.sorted().joined(separator: ", ")) — nic nie zmieniono") }
        }
        let skillFlags = ["--skills", "--add-skills", "--remove-skills"]
        if skillFlags.contains(where: { option($0, in: args) != nil }) {
            let skills = try await service.listSkills().map(\.id)
            for flag in skillFlags { try SkillboxService.requireKnown(csv(flag, in: args), among: skills, kind: "skille") }
            if option("--skills", in: args) != nil { patch.skillIDs = csv("--skills", in: args) }
            patch.addedSkillIDs = csv("--add-skills", in: args)
            patch.removedSkillIDs = csv("--remove-skills", in: args)
        }
        let serverFlags = ["--servers", "--add-servers", "--remove-servers"]
        if serverFlags.contains(where: { option($0, in: args) != nil }) {
            let servers = try await service.mcpConfiguration().servers
            func ids(_ flag: String) throws -> [UUID] {
                let names = Set(csv(flag, in: args))
                let unknown = names.subtracting(servers.map(\.name))
                guard unknown.isEmpty else { throw SkillboxError.mcpConflict("nieznane serwery MCP: \(unknown.sorted().joined(separator: ", ")) — nic nie zmieniono") }
                return servers.filter { names.contains($0.name) }.map(\.id)
            }
            if option("--servers", in: args) != nil { patch.serverIDs = try ids("--servers") }
            patch.addedServerIDs = try ids("--add-servers")
            patch.removedServerIDs = try ids("--remove-servers")
        }
        if option("--docs", in: args) != nil {
            let ids = csv("--docs", in: args)
            try SkillboxService.requireKnown(ids, among: try await service.docsConfiguration().docs.map(\.id), kind: "dokumenty")
            guard ids.count <= 1 else { throw SkillboxError.docConflict("projekt może mieć jeden dokument: \(ids.sorted().joined(separator: ", "))") }
            patch.docIDs = ids
        }
        func plugins(_ flag: String) async throws -> [UUID] {
            var ids: [UUID] = []
            for name in csv(flag, in: args) { ids.append(try await resolvePlugin(name, service: service).id) }
            return ids
        }
        if option("--plugins", in: args) != nil { patch.claudePluginIDs = try await plugins("--plugins") }
        patch.addedClaudePluginIDs = try await plugins("--add-plugins")
        patch.removedClaudePluginIDs = try await plugins("--remove-plugins")
        func hooks(_ flag: String) async throws -> [UUID] {
            var ids: [UUID] = []
            for name in csv(flag, in: args) { ids.append(try await resolveHook(name, service: service).id) }
            return ids
        }
        if option("--hooks", in: args) != nil { patch.hookIDs = try await hooks("--hooks") }
        patch.addedHookIDs = try await hooks("--add-hooks")
        patch.removedHookIDs = try await hooks("--remove-hooks")
        return patch
    }

    /// A selection as the picker shows it, with names instead of ids.
    static func describe(_ selection: AttachmentSelection, service: SkillboxService) async throws -> [String] {
        let servers = Dictionary(uniqueKeysWithValues: try await service.mcpConfiguration().servers.map { ($0.id, $0.name) })
        let plugins = Dictionary(uniqueKeysWithValues: try await service.libraryClaudePlugins().map { ($0.id, $0.name) })
        let hooks = Dictionary(uniqueKeysWithValues: try await service.libraryHooks().map { ($0.id, $0.name) })
        let list: ([String]) -> String = { $0.isEmpty ? "—" : $0.joined(separator: ", ") }
        return [
            "narzędzia\t\(list(selection.tools.map(\.rawValue)))",
            "skille\t\(list(selection.skillIDs))",
            "serwery MCP\t\(list(selection.serverIDs.map { servers[$0] ?? $0.uuidString }))",
            "dokumenty\t\(list(selection.docIDs))",
            "pluginy\t\(list((selection.claudePluginIDs ?? []).map { plugins[$0] ?? $0.uuidString }))",
            "hooki\t\(list((selection.hookIDs ?? []).map { hooks[$0] ?? $0.uuidString }))"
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
