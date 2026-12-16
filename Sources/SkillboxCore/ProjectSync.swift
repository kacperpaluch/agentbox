import Foundation

private struct SyncBackupMetadata: Codable {
    var createdAt: Date
    var entries: [SyncBackupEntry]
}

private struct SyncBackupEntry: Codable {
    var targetRelativePath: String
    var savedName: String?
    var existed: Bool
}

extension SkillboxService {
    /// `projectIDs` narrows the run to a group or a selection; `nil` means every project. An id that
    /// is not a project is refused before anything is previewed, never silently skipped.
    ///
    /// A project that cannot be synchronized as it is — a conflict, work that would be overwritten —
    /// comes back with its reason. It used to throw here, and one edited `AGENTS.md` kept every
    /// other project from synchronizing.
    ///
    /// A project whose folder is gone is left out: there is nothing to write into, and its preview
    /// used to throw and stop every other project from synchronizing. Callers report the ones left
    /// out through `projectsWithoutFolder`.
    public func previewAllProjectsSync(projectIDs: Set<UUID>? = nil, progress: SyncProgressHandler? = nil) async throws -> [ProjectSyncPlan] {
        var projects = try await listProjects()
        if let projectIDs {
            if let unknown = projectIDs.first(where: { id in !projects.contains { $0.id == id } }) { throw SkillboxError.projectNotFound(unknown.uuidString) }
            projects = projects.filter { projectIDs.contains($0.id) }
        }
        projects = projects.filter { Self.projectFolderExists($0.path) }
        var plans: [ProjectSyncPlan] = []
        for project in projects {
            await progress?(SyncProgress(done: plans.count, total: projects.count, label: "Sprawdzam \(project.name)"))
            do {
                let preview = try await previewProjectSync(projectID: project.id)
                plans.append(ProjectSyncPlan(project: project, preview: preview, problem: preview.editsProblem))
            } catch { plans.append(ProjectSyncPlan(project: project, preview: ProjectSyncPreview(skills: [], mcp: []), problem: error.localizedDescription)) }
        }
        return plans
    }

    /// Computes every preview before the first write. A blocked project is reported and left alone.
    /// The others are synchronized transactionally; a failed write is rolled back and stops the run, so the caller always learns exactly which projects were written, which was rolled back,
    /// and which were never attempted.
    @discardableResult
    public func syncAllProjectsTransactions(projectIDs: Set<UUID>? = nil, progress: SyncProgressHandler? = nil) async throws -> [ProjectSyncOutcome] {
        let plans = try await previewAllProjectsSync(projectIDs: projectIDs, progress: progress)
        var outcomes: [ProjectSyncOutcome] = []
        var failed = false
        for plan in plans {
            if let problem = plan.problem { outcomes.append(ProjectSyncOutcome(plan: plan, state: .blocked(problem))); continue }
            guard !failed else { outcomes.append(ProjectSyncOutcome(plan: plan, state: .skipped)); continue }
            await progress?(SyncProgress(done: outcomes.count, total: plans.count, label: "Synchronizuję \(plan.project.name)"))
            do {
                // Previewed again right before its own write: by the time the
                // tenth project is written its plan is as old as nine synchronizations — writing it,
                // and backing up only the targets it named, would apply a library that has moved on.
                let result = try await applySync(projectID: plan.project.id)
                // `wasUpToDate` answers about files only, because that is what decides whether a
                // backup is worth taking. A missing plugin is still work done, so the reported
                // outcome asks about it separately instead of claiming the project was untouched.
                let upToDate = result.wasUpToDate && result.preview.missingPlugins.isEmpty
                outcomes.append(ProjectSyncOutcome(plan: plan, state: upToDate ? .upToDate : .synced))
            } catch {
                outcomes.append(ProjectSyncOutcome(plan: plan, state: .failed(error.localizedDescription)))
                failed = true
            }
        }
        await progress?(SyncProgress(done: outcomes.count, total: plans.count, label: "Gotowe"))
        return outcomes
    }

    /// One row per project answering "does this project still match the library?" without making
    /// the user open every preview. A blocked project is reported, not thrown, so one bad project
    /// never hides the state of the others.
    public func projectStatuses(progress: SyncProgressHandler? = nil) async throws -> [ProjectStatus] {
        var statuses: [ProjectStatus] = []
        let projects = try await listProjects()
        let catalog = try await store.catalog()
        // Every project compares against the same library copy, so each library skill is read once
        // per run instead of once per project and client. Only the project side is read per project.
        let library = await store.skillsDirectory
        let used = Set(projects.flatMap { SkillboxService.selectedSkills(in: catalog, for: $0).map(\.id) })
        var libraryTrees: [String: SkillTree] = [:]
        for id in used { libraryTrees[id] = try? SkillTree.read(library.appending(path: id)) }
        for project in projects {
            await progress?(SyncProgress(done: statuses.count, total: projects.count, label: "Sprawdzam \(project.name)"))
            guard Self.projectFolderExists(project.path) else {
                statuses.append(ProjectStatus(projectID: project.id, state: .missing)); continue
            }
            do {
                let preview = try await previewProjectSync(projectID: project.id, libraryTrees: libraryTrees)
                if let problem = preview.editsProblem { statuses.append(ProjectStatus(projectID: project.id, state: .blocked(problem))); continue }
                // A plugin Claude Code has not been asked for yet is as pending as a missing skill:
                // without it here a project stayed `synchronized` while its selection was not applied.
                let hooks = preview.hooks.filter(\.changed)
                let added = preview.skills.reduce(0) { $0 + $1.added.count } + preview.mcp.reduce(0) { $0 + $1.added.count } + (preview.docs.first?.added.count ?? 0) + preview.missingPlugins.count + hooks.reduce(0) { $0 + $1.added.count }
                // Everything above counts *names*: a skill id, a server name, a document id. A
                // server whose command was corrected or a document rewritten in place keeps its
                // name, so the project kept reporting itself as synchronized while its files no
                // longer matched the library. Skills need no such pass: `skillPreview` compares them.
                let selected = SkillboxService.selectedSkills(in: catalog, for: project)
                let drifted = await driftedTargets(preview, skills: selected)
                // A hook file changed by hand still names nothing as added or updated; it counts once.
                let outdated = preview.skills.reduce(0) { $0 + $1.updated.count } + drifted
                    + hooks.reduce(0) { $0 + max($1.updated.count, $1.added.isEmpty && $1.removed.isEmpty ? 1 : 0) }
                let removed = preview.skills.reduce(0) { $0 + $1.removed.count } + preview.mcp.reduce(0) { $0 + $1.removed.count } + (preview.docs.first?.removed.count ?? 0) + hooks.reduce(0) { $0 + $1.removed.count }
                let stale = preview.mcp.contains { $0.staleFile != nil } ? 1 : 0
                statuses.append(ProjectStatus(
                    projectID: project.id,
                    state: added + outdated + removed + stale == 0 ? .synced : .pending(added: added, outdated: outdated, removed: removed + stale)
                ))
            } catch {
                statuses.append(ProjectStatus(projectID: project.id, state: .blocked(error.localizedDescription)))
            }
        }
        return statuses
    }

    /// Removes everything Agentbox wrote into a project, using its manifests as the only source of
    /// truth, and leaves the project folder otherwise untouched — for every client, enabled or not.
    ///
    /// `commit` runs as the last step of the same transaction: when it fails, the files removed
    /// here are put back. `updateProject` uses it to save the project's new folder, and refuses to
    /// take edited copies away on the way; an explicit cleanup removes them too.
    @discardableResult
    public func unsyncProject(id: UUID, overwritingEdits: Bool = true, commit: (() async throws -> Void)? = nil) async throws -> [String] {
        let config = try await store.configuration()
        guard let project = config.resolvedProjects.first(where: { $0.id == id }) else { throw SkillboxError.projectNotFound(id.uuidString) }
        let url = URL(fileURLWithPath: project.path)
        let tools = Tool.allCases.filter { project.tools.contains($0) }
        let others = try Self.toolsWithFiles(in: url).subtracting(tools)
        return try await removeManagedFiles(in: url, targets: Self.skillTargets(project: url, tools: tools + Tool.allCases.filter(others.contains)),
                                            mcpTools: tools + Tool.allCases.filter(others.contains), hookTools: Array(try HookRenderer.managedTools(url)),
                                            removingDocs: true, overwritingEdits: overwritingEdits, commit: commit)
    }

    /// Clients with an Agentbox manifest in the project, whether or not this Mac uses them.
    private static func toolsWithFiles(in project: URL) throws -> Set<Tool> {
        var found = try MCPRenderer.managedTools(project).union(HookRenderer.managedTools(project))
        for tool in Tool.allCases {
            let paths = [tool.projectSkillsPath, tool.legacyProjectSkillsPath].compactMap { $0 }
            if paths.contains(where: { FileManager.default.fileExists(atPath: project.appending(path: $0).appending(path: ".skillbox.json").path) }) { found.insert(tool) }
        }
        return found
    }

    /// What `cleanDisabledTools` did: how many items left each project, and the projects it could
    /// not clean with the reason.
    public struct ToolCleanup: Sendable {
        public var cleaned: [(project: String, items: Int)] = []
        public var failed: [(project: String, reason: String)] = []
    }

    /// Removes from every project what Agentbox wrote for the clients switched off in the settings.
    /// A folder another enabled client reads stays, and so do copies edited in the project: that
    /// project is reported instead. Each project is one transaction. User directories are left alone.
    public func cleanDisabledTools() async throws -> ToolCleanup {
        let config = try await store.configuration()
        let disabled = Tool.allCases.filter { !config.activeTools.contains($0) }
        var result = ToolCleanup()
        guard !disabled.isEmpty else { return result }
        for project in config.projects.sorted(by: { $0.name < $1.name }) where Self.projectFolderExists(project.path) {
            let url = URL(fileURLWithPath: project.path)
            do {
                let found = try Self.toolsWithFiles(in: url)
                let tools = disabled.filter(found.contains)
                guard !tools.isEmpty else { continue }
                let kept = Set(try Self.skillTargets(project: url, tools: config.activeTools).filter { !$0.isLegacy }.map(\.resolved))
                let targets = try Self.skillTargets(project: url, tools: tools).filter { !kept.contains($0.resolved) }
                let managed = try MCPRenderer.managedTools(url), hooks = try HookRenderer.managedTools(url)
                let removed = try await removeManagedFiles(in: url, targets: targets, mcpTools: tools.filter(managed.contains), hookTools: tools.filter(hooks.contains),
                                                           removingDocs: false, overwritingEdits: false)
                if !removed.isEmpty { result.cleaned.append((project.name, removed.count)) }
            } catch { result.failed.append((project.name, error.localizedDescription)) }
        }
        return result
    }

    private func removeManagedFiles(in projectURL: URL, targets skillTargets: [SkillTarget], mcpTools: [Tool], hookTools: [Tool], removingDocs: Bool, overwritingEdits: Bool, commit: (() async throws -> Void)? = nil) async throws -> [String] {
        let fm = FileManager.default
        let library = await store.skillsDirectory
        let secrets = try await store.secrets()
        let mcpPreviews = try mcpTools.map { try MCPRenderer.preview(tool: $0, project: projectURL, servers: [], secrets: secrets) }
        let hookPreviews = try HookRenderer.previews(HookRenderer.projectTargets(projectURL, tools: hookTools), hooks: [])
        // Every manifest is read before the first removal, so a damaged one stops the run up front.
        let managed = try skillTargets.map { ($0, try SkillboxService.managedSkillIDs(at: $0.url)) }
        if !overwritingEdits {
            let skills = try skillTargets.map { try SkillboxService.skillPreview(tool: $0.tool, target: $0.url, current: [], library: library) }
            if let problem = ProjectSyncPreview(skills: skills, mcp: mcpPreviews, hooks: hookPreviews).editsProblem { throw SkillboxError.invalidInput(problem) }
        }
        let docPreviews = removingDocs ? try DocsRenderer.preview(project: projectURL, doc: nil) : []
        var targets = skillTargets.map(\.url)
        targets += mcpPreviews.map { URL(fileURLWithPath: $0.file) }
        targets += mcpPreviews.compactMap { $0.staleFile.map(URL.init(fileURLWithPath:)) }
        targets += docPreviews.map { URL(fileURLWithPath: $0.file) }
        targets += hookPreviews.map { URL(fileURLWithPath: $0.file) }
        targets.append(HookRenderer.projectManifest(projectURL))
        // Only the manifests — backing up the whole .skillbox directory would copy the backup
        // directory into itself.
        targets.append(projectURL.appending(path: ".skillbox/mcp-manifest.json"))
        targets.append(MCPRenderer.digestsURL(projectURL))
        targets.append(projectURL.appending(path: ".skillbox/docs-manifest.json"))
        var unique: [URL] = []
        for target in targets where !unique.contains(target) { unique.append(target) }
        let scratch = Self.scratchDirectory()
        defer { if !Self.shouldKeepScratch(scratch) { try? FileManager.default.removeItem(at: scratch) } }
        let (backup, metadata) = try Self.makeSyncBackup(project: projectURL, targets: unique, in: scratch)
        var removed: [String] = []
        do {
            for (target, ids) in managed {
                for skillID in ids.sorted() {
                    let directory = target.url.appending(path: skillID)
                    if fm.fileExists(atPath: directory.path) { try fm.removeItem(at: directory) }
                    removed.append("\(String(target.url.path.dropFirst(projectURL.path.count + 1)))/\(skillID)")
                }
                let manifest = target.url.appending(path: ".skillbox.json")
                if fm.fileExists(atPath: manifest.path) { try fm.removeItem(at: manifest) }
                if !ids.isEmpty { Self.removeIfEmpty(target.url); Self.removeIfEmpty(target.url.deletingLastPathComponent()) }
            }
            if !mcpPreviews.isEmpty {
                try MCPRenderer.apply(previews: mcpPreviews, project: projectURL, history: mcpHistoryDirectory)
                removed += mcpPreviews.flatMap { preview in preview.removed.map { "\(URL(fileURLWithPath: preview.file).lastPathComponent): \($0)" } }
                // `.codex` and `.vibe` may have held nothing but the file just removed.
                for folder in mcpPreviews.filter({ !$0.removed.isEmpty }).map({ URL(fileURLWithPath: $0.file).deletingLastPathComponent() }) where folder.path != projectURL.path {
                    Self.removeIfEmpty(folder)
                }
            }
            if !hookPreviews.isEmpty {
                try HookRenderer.apply(hookPreviews, history: mcpHistoryDirectory)
                removed += hookPreviews.flatMap { preview in preview.removed.map { "\(URL(fileURLWithPath: preview.file).lastPathComponent): hook \($0)" } }
                for preview in hookPreviews where preview.content.isEmpty { Self.removeIfEmpty(URL(fileURLWithPath: preview.file).deletingLastPathComponent()) }
            }
            if removingDocs {
                for manifest in [projectURL.appending(path: ".skillbox/mcp-manifest.json"), MCPRenderer.digestsURL(projectURL)] where fm.fileExists(atPath: manifest.path) {
                    try fm.removeItem(at: manifest)
                }
                try DocsRenderer.apply(previews: docPreviews, project: projectURL)
                removed += docPreviews.flatMap { preview in preview.removed.map { "\(URL(fileURLWithPath: preview.file).lastPathComponent): \($0)" } }
                let docsManifest = projectURL.appending(path: ".skillbox/docs-manifest.json")
                if fm.fileExists(atPath: docsManifest.path) { try fm.removeItem(at: docsManifest) }
                // The manifest was the last thing Agentbox kept there; an emptied .skillbox is ours
                // to take away too instead of leaving clutter in the user's repository.
                Self.removeLegacyBackupDirectories(projectURL)
            }
            Self.removeIfEmpty(projectURL.appending(path: ".skillbox"))
            try Self.injectedFailure?("unsync:commit")
            try await commit?()
        } catch {
            throw Self.rollingBack(error, project: projectURL, backup: backup, metadata: metadata, scratch: scratch)
        }
        return removed
    }

    /// `.git/info/exclude` protects only the clone it lives in. A teammate who clones the
    /// repository gets no protection at all, so a project can opt into the tracked `.gitignore`.
    /// Entries go in a marked block and are never removed from lines the user wrote.
    static func updateProjectGitignore(_ project: URL, files: [URL]) throws {
        let marker = "# Agentbox: wygenerowane konfiguracje MCP (mogą zawierać lokalne sekrety)"
        let url = project.appending(path: ".gitignore")
        var entries = files.map { file -> String in
            let path = file.path, root = project.path
            return path.hasPrefix(root + "/") ? String(path.dropFirst(root.count + 1)) : file.lastPathComponent
        }
        entries.append(".skillbox/")
        var text = try SkillboxService.existingText(at: url)
        let present = Set(text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) })
        let missing = entries.filter { !present.contains($0) }.sorted()
        guard !missing.isEmpty else { return }
        if !text.isEmpty && !text.hasSuffix("\n") { text += "\n" }
        if !text.contains(marker) { text += (text.isEmpty ? "" : "\n") + marker + "\n" }
        text += missing.joined(separator: "\n") + "\n"
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    static func scratchDirectory() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "agentbox-sync-\(UUID().uuidString)")
    }

    /// Versions up to 0.7.0 kept a history of sync backups inside each project. They protected
    /// nothing that the library plus `unsyncProject` cannot reproduce, so they are removed after
    /// the next successful sync rather than left behind as clutter in the user's repositories.
    ///
    /// Only when `.skillbox` really is a folder of this project: a symbolic link there points
    /// somewhere else, and a directory that merely carries the historical name is not ours to
    /// delete. Failing to remove clutter is not a reason to report a finished sync as failed.
    static func removeLegacyBackupDirectories(_ project: URL) {
        let fm = FileManager.default
        let container = project.appending(path: ".skillbox")
        guard (try? fm.attributesOfItem(atPath: container.path)[.type] as? FileAttributeType) == .typeDirectory,
              container.resolvingSymlinksInPath().standardizedFileURL.path == project.resolvingSymlinksInPath().standardizedFileURL.path + "/.skillbox" else { return }
        for name in ["sync-backups", "mcp-backups"] {
            let directory = project.appending(path: ".skillbox/\(name)")
            if fm.fileExists(atPath: directory.path) { try? fm.removeItem(at: directory) }
        }
    }

    public func previewProjectSync(projectID: UUID) async throws -> ProjectSyncPreview {
        try await previewProjectSync(projectID: projectID, libraryTrees: nil)
    }

    /// `libraryTrees` are library skills already read for this run (see `projectStatuses`).
    func previewProjectSync(projectID: UUID, libraryTrees: [String: SkillTree]?) async throws -> ProjectSyncPreview {
        let config = try await store.configuration()
        guard let project = config.resolvedProjects.first(where: { $0.id == projectID }) else { throw SkillboxError.projectNotFound(projectID.uuidString) }
        let catalog = try await store.catalog()
        let selected = SkillboxService.selectedSkills(in: catalog, for: project)
        let library = await store.skillsDirectory
        let skills = try Self.skillTargets(project: URL(fileURLWithPath: project.path), tools: project.tools).map { target in
            try SkillboxService.skillPreview(tool: target.tool, tools: target.tools, target: target.url, current: target.isLegacy ? [] : selected, library: library, libraryTrees: libraryTrees)
        }
        let ids = config.selections[project.id.uuidString]?.claudePluginIDs ?? []
        let plugins = try await previewClaudePlugins(projectPath: project.path, ids: ids)
        return ProjectSyncPreview(skills: skills, mcp: try await previewMCP(projectID: projectID), docs: try await previewDocs(projectID: projectID), plugins: plugins,
                                  hooks: try await previewHooks(projectID: projectID))
    }

    /// True when synchronizing would write exactly what is already on disk.
    ///
    /// The skill timestamps in the manifest are only good to the second, because `catalog.json`
    /// stores `updatedAt` that way. That precision is fine for showing drift, but not for deciding
    /// to skip a write: a skill edited in the same second as the last sync would never be copied.
    /// The decision therefore compares the managed directories byte for byte. It costs about as
    /// much as the copy it avoids, and saves a full backup on top of that.
    func isUpToDate(_ preview: ProjectSyncPreview, skills: [Skill]) async -> Bool {
        guard preview.skills.allSatisfy({ $0.added.isEmpty && $0.removed.isEmpty }) else { return false }
        guard preview.mcp.allSatisfy({ $0.staleFile == nil }) else { return false }
        // A change of ownership is a change even when the bytes already match: an `AGENTS.md`
        // identical to the assigned document still needs its manifest, or the project stays
        // "pending" forever and the next edit of that document is refused as a conflict.
        guard preview.docs.allSatisfy({ $0.leaveAsIs || ($0.added.isEmpty && $0.removed.isEmpty) }) else { return false }
        guard preview.mcp.allSatisfy({ $0.added.isEmpty && $0.removed.isEmpty }) else { return false }
        guard preview.hooks.allSatisfy({ !$0.changed }) else { return false }
        return await driftedTargets(preview, skills: skills, includingRenamed: true) == 0
    }

    /// How many managed targets hold bytes other than the ones a synchronization would write.
    ///
    /// This is the question the project status has to ask. Its own `added`/`removed` lists only say
    /// which *names* appeared or disappeared, and a corrected MCP command, an edited document or a
    /// skill changed straight in the library folder keeps every name exactly as it was.
    ///
    /// By default a target whose name lists already report the change is not counted again, so the
    /// status does not show the same server as both added and outdated. `isUpToDate` passes
    /// `includingRenamed` because it needs one plain yes-or-no about the files.
    func driftedTargets(_ preview: ProjectSyncPreview, skills: [Skill], includingRenamed: Bool = false) async -> Int {
        let library = await store.skillsDirectory
        var count = 0
        // Skills only for `includingRenamed`: `skillPreview` already compares every managed skill
        // byte for byte and lists a differing one as `updated`, so a target with empty lists matches.
        for item in preview.skills where includingRenamed {
            let target = URL(fileURLWithPath: item.target)
            if skills.contains(where: { !Self.directoryMatches(library.appending(path: $0.id), target.appending(path: $0.id)) }) { count += 1 }
        }
        count += preview.mcp.filter { (includingRenamed || ($0.added.isEmpty && $0.removed.isEmpty)) && !Self.fileMatches($0.file, content: $0.content) }.count
        count += preview.docs.filter { !$0.leaveAsIs && (includingRenamed || ($0.added.isEmpty && $0.removed.isEmpty)) && !Self.fileMatches($0.file, content: $0.content) }.count
        return count
    }

    /// True when the file already holds exactly `content`. Empty content means "this file should not
    /// exist", so a missing file matches it.
    static func fileMatches(_ path: String, content: String) -> Bool {
        let existing = try? String(contentsOf: URL(fileURLWithPath: path), encoding: .utf8)
        return content.isEmpty ? existing == nil : existing == content
    }

    /// The same resource comparison as update previews: bytes, directories, links and permissions.
    /// A chmod-only update must reach the project too, rather than being skipped as identical text.
    static func directoryMatches(_ source: URL, _ copy: URL) -> Bool {
        do { return try SkillTree.read(source) == SkillTree.read(copy) }
        catch { return false }
    }

    @discardableResult
    public func syncProjectTransaction(projectID: UUID, overwritingEdits: Bool = false) async throws -> ProjectSyncPreview {
        try await applySync(projectID: projectID, overwritingEdits: overwritingEdits).preview
    }

    /// The body of `syncProjectTransaction`, plus the one extra answer the all-projects run needs:
    /// were the files already current? Working that out means comparing every managed skill
    /// directory byte for byte, and the caller used to do it a second time on its own.
    ///
    /// Work done in the project — an edited skill, a changed MCP entry — stops it before anything is
    /// written. `overwritingEdits` is the user's explicit answer to the list the preview showed.
    private func applySync(projectID: UUID, overwritingEdits: Bool = false) async throws -> (preview: ProjectSyncPreview, wasUpToDate: Bool) {
        let preview = try await previewProjectSync(projectID: projectID)
        if !overwritingEdits, let problem = preview.editsProblem { throw SkillboxError.invalidInput(problem) }
        let config = try await store.configuration()
        guard let project = config.resolvedProjects.first(where: { $0.id == projectID }) else { throw SkillboxError.projectNotFound(projectID.uuidString) }
        let projectURL = URL(fileURLWithPath: project.path)
        let pluginIDs = config.selections[project.id.uuidString]?.claudePluginIDs ?? []
        // Independent of the sync content and idempotent, so it also runs for an unchanged project
        // whose owner has just switched the option on.
        if project.manageGitignore == true { try Self.updateProjectGitignore(projectURL, files: preview.mcp.map { URL(fileURLWithPath: $0.file) }) }
        // Same reasoning: whether the generated files are excluded from Git does not depend on
        // whether their content changed.
        try MCPRenderer.protectGeneratedFiles(projectURL, previews: preview.mcp)
        if !project.skillIDs.isEmpty { try MCPRenderer.protectSharedSkills(projectURL) }
        // A plugin is installed by Claude Code, outside Agentbox's managed file manifests, so this
        // runs even when skills, MCP and docs are already current. It goes first because the CLI
        // reaches the network: installing last meant a flaky install rolled back skills, MCP and
        // docs that had just been written correctly, instead of leaving the project unsynchronized
        // with its files untouched.
        try await applyLibraryClaudePlugins(projectPath: project.path, ids: pluginIDs)
        // Writing identical bytes would still produce a full backup of every managed directory.
        // One "synchronize everything" run then buried the recovery list under a dozen useless
        // snapshots taken in the same second.
        let selected = SkillboxService.selectedSkills(in: try await store.catalog(), for: project)
        if await isUpToDate(preview, skills: selected) {
            // The files already match, but the manifest still records the timestamps from the last
            // write. Restamping it — Agentbox's own bookkeeping, no backup needed — keeps the
            // project's status honest instead of reporting drift that does not exist. An empty
            // selection has no manifest to restamp; writing one would recreate the clutter the
            // sync path just learned not to leave behind.
            if !selected.isEmpty {
                for target in try Self.skillTargets(project: projectURL, tools: project.tools) where !target.isLegacy {
                    try SkillboxService.writeSkillManifest(selected, to: target.url)
                }
            }
            // Nothing to write, but manifests older than the content digests get them here —
            // otherwise an edit made in the project later could not be told from a library update.
            try MCPRenderer.apply(previews: preview.mcp, project: projectURL, history: mcpHistoryDirectory)
            try DocsRenderer.apply(previews: preview.docs, project: projectURL)
            Self.removeLegacyBackupDirectories(projectURL)
            return (preview, true)
        }
        var targets = preview.skills.map { URL(fileURLWithPath: $0.target) }
        targets += preview.mcp.map { URL(fileURLWithPath: $0.file) }
        targets += preview.mcp.compactMap { $0.staleFile.map(URL.init(fileURLWithPath:)) }
        targets.append(projectURL.appending(path: ".skillbox/mcp-manifest.json"))
        targets.append(MCPRenderer.digestsURL(projectURL))
        targets += preview.docs.map { URL(fileURLWithPath: $0.file) }
        targets.append(projectURL.appending(path: ".skillbox/docs-manifest.json"))
        targets += preview.hooks.map { URL(fileURLWithPath: $0.file) }
        targets.append(HookRenderer.projectManifest(projectURL))
        var unique: [URL] = []
        for target in targets where !unique.contains(target) { unique.append(target) }
        // The rollback copy exists only for the duration of this write. Once the sync succeeds it
        // protects nothing: the library is the source of truth, the manifests say what Agentbox
        // owns, and `unsyncProject` removes it all cleanly. Keeping it around only produced
        // directories of stale copies.
        let scratch = Self.scratchDirectory()
        defer { if !Self.shouldKeepScratch(scratch) { try? FileManager.default.removeItem(at: scratch) } }
        let (backup, metadata) = try Self.makeSyncBackup(project: projectURL, targets: unique, in: scratch)

        do {
            _ = try await syncProject(id: projectID)
            // The MCP and document previews were computed above; re-deriving them here read the
            // whole library and every managed project file a second time for nothing.
            _ = try await syncMCP(projectID: projectID, previews: preview.mcp)
            _ = try await syncDocs(projectID: projectID, previews: preview.docs)
            // Planned again: a plugin installed above may have rewritten `.claude/settings.local.json`,
            // and a plan made before that would put the file back without the plugin.
            try HookRenderer.apply(try await previewHooks(projectID: projectID), history: mcpHistoryDirectory)
            Self.removeLegacyBackupDirectories(projectURL)
            return (preview, false)
        } catch {
            throw Self.rollingBack(error, project: projectURL, backup: backup, metadata: metadata, scratch: scratch)
        }
    }

    /// Puts the project back and returns the error to report.
    ///
    /// A rollback that itself fails used to be swallowed by `try?`, after which `defer` deleted the
    /// only copy of the original files: the user was told the operation had been undone while the
    /// project sat half-written and the rescue copy was gone. Now both failures are named, and the
    /// backup directory is deliberately leaked so its path in the message points at something that
    /// still exists.
    private static func rollingBack(_ error: Error, project: URL, backup: URL, metadata: SyncBackupMetadata, scratch: URL) -> Error {
        var report = RollbackReport()
        report.attempt("projekt \(project.lastPathComponent)") {
            try applySyncBackup(project: project, backup: backup, metadata: metadata)
        }
        if !report.succeeded { KeptScratch.keep(scratch) }
        return report.error(after: error, keeping: report.succeeded ? nil : backup.path)
    }

    /// The rollback rule, reachable from a test: a backup that cannot be applied must surface both
    /// failures and keep its directory.
    static func rollingBackForTests(_ error: Error, project: URL, backup: URL, relativePath: String, scratch: URL) -> Error {
        rollingBack(error, project: project, backup: backup,
                    metadata: SyncBackupMetadata(createdAt: .now, entries: [SyncBackupEntry(targetRelativePath: relativePath, savedName: "item-0", existed: true)]),
                    scratch: scratch)
    }

    static func shouldKeepScratch(_ url: URL) -> Bool { KeptScratch.contains(url) }

    private static func makeSyncBackup(project: URL, targets: [URL], in backupRoot: URL) throws -> (URL, SyncBackupMetadata) {
        let fm = FileManager.default
        let backup = backupRoot.appending(path: UUID().uuidString)
        // The copies can hold a generated MCP file with a token, like every other rollback copy.
        try fm.createDirectory(at: backupRoot, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try fm.createDirectory(at: backup, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var entries: [SyncBackupEntry] = []
        for (index, target) in targets.enumerated() {
            // Compared as spelled: every target is the project's path with something appended, and
            // standardizing rewrites `/private/tmp` only for the ones that already exist.
            guard target.path.hasPrefix(project.path + "/") else { throw SkillboxError.unsafePath(target.path) }
            let relative = String(target.path.dropFirst(project.path.count + 1))
            _ = try targetURL(project: project, relativePath: relative)
            let existed = fm.fileExists(atPath: target.path)
            let savedName = existed ? "item-\(index)" : nil
            if let savedName { try fm.copyItem(at: target, to: backup.appending(path: savedName)) }
            entries.append(SyncBackupEntry(targetRelativePath: relative, savedName: savedName, existed: existed))
        }
        let metadata = SyncBackupMetadata(createdAt: .now, entries: entries)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(metadata).write(to: backup.appending(path: "metadata.json"), options: .atomic)
        return (backup, metadata)
    }

    private static func applySyncBackup(project: URL, backup: URL, metadata: SyncBackupMetadata) throws {
        let fm = FileManager.default
        for entry in metadata.entries.reversed() {
            let target = try targetURL(project: project, relativePath: entry.targetRelativePath)
            if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
            if entry.existed, let savedName = entry.savedName {
                let saved = backup.appending(path: savedName)
                guard fm.fileExists(atPath: saved.path) else { throw SkillboxError.invalidInput("backup nie zawiera \(savedName)") }
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: saved, to: target)
            }
        }
    }

    private static func targetURL(project: URL, relativePath: String) throws -> URL {
        guard !relativePath.isEmpty, !relativePath.hasPrefix("/"), !relativePath.split(separator: "/").contains("..") else { throw SkillboxError.unsafePath(relativePath) }
        return project.appending(path: relativePath)
    }

}
