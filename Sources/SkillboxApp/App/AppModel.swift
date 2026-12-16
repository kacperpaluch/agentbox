import SwiftUI
import SkillboxCore

@MainActor @Observable final class AppModel {
    var skills: [Skill] = []
    var projects: [Project] = []
    var selection: String?
    var markdown = ""
    var message = ""
    var isWorking = false
    /// Set while a run that walks project by project is going, so the overlay can say "3/30
    /// Synchronizuję agentbox" instead of spinning anonymously. `nil` means "no countable work".
    var progress: SyncProgress?
    /// Handed to the service so each project it finishes moves the bar. Every hop lands on the main
    /// actor in order, so the label can never show a step the run has already passed.
    private var progressHandler: SyncProgressHandler { { value in await MainActor.run { self.progress = value } } }
    var updateAvailable = Set<String>()
    var hasCheckedUpdates = false
    /// Which sidebar section is open; the menu bar switches it too.
    var section: SectionKind? = .library
    var showsHistory = false
    /// Set by the menu bar; `Projekty` opens its preview of all projects and clears it.
    var requestsSyncAll = false
    /// Places, cost, quality and audit per skill — the columns of the skill list.
    var skillOverviews: [String: SkillOverview] = [:]
    /// Uses in the last 30 days per skill, from the clients' session logs.
    var skillUsage: [String: SkillUsage] = [:]
    private var usageLoadedAt = Date.distantPast
    /// Skills the source repositories added since they were last recorded, from the last check.
    var upstreamPending: [UpstreamSkill] = []
    /// The last `Sprawdź serwery`, per server name.
    var mcpCheck: [String: MCPCheckResult] = [:]
    var hookCheck: [String: HookCheckResult] = [:]
    var gitStatus: LibraryGitStatus?
    var mcpBackups: [MCPBackup] = []
    var updateReview: SkillUpdatePlan?
    var reviewIncludesSync = false
    var automaticBackupError: String?
    var rootPath: String
    var mcp = MCPConfiguration()
    var docs = DocsConfiguration()
    var operationLog: [OperationLogEntry] = []
    var librarySnapshots: [LibrarySnapshot] = []
    var fullBackups: [FullBackupInfo] = []
    var trashedSkills: [TrashedSkill] = []
    var statuses: [UUID: ProjectStatus] = [:]
    /// The "Ten Mac" row: what synchronizing the global skill choice would change. `nil` while the
    /// Mac has no client ticked and nothing of Agentbox's is left in its user directories.
    var globalState: ProjectStatus.State?
    /// Bumped by every `reload()`, so a view that reads something derived from the library (the
    /// inspector's report) knows when to read it again.
    private(set) var generation = 0
    var isCheckingStatuses = false
    /// Projects exactly as they are stored. `projects` carries the settings synchronization uses,
    /// which for a project following a parent folder are the folder's — saving those back would
    /// freeze a copy into the project and break the inheritance the user asked for.
    var storedProjects: [Project] = []
    var projectRoots: [ProjectRoot] = []
    /// Every place's attachments, exactly as `selections.json` holds them. One map for projects,
    /// parent folders and this Mac alike — the Mac under the key `"global"`.
    var selections: [String: AttachmentSelection] = [:]
    /// Clients this Mac uses. Pickers offer only these; the others are skipped by every sync.
    var enabledTools = Tool.allCases
    var claudePluginLibrary: [ClaudePluginDefinition] = []
    var hookLibrary: [HookDefinition] = []
    /// What this Mac itself gets. A view onto `selections`, so `Projekty` can list it as a row.
    var global: AttachmentSelection { selections[SelectionTarget.global.storageKey] ?? AttachmentSelection() }
    var detectedFolders: [DetectedProjectFolder] = []
    /// Skill folders written straight into the library that the catalog does not list yet.
    var unregisteredSkills: [UnregisteredSkill] = []
    /// `SKILL.md` texts for searching the library by content; refreshed by `reload()`, which only
    /// rereads files whose modification date changed.
    var skillTexts: [String: SkillSearchText] = [:]
    /// Set when the library folder cannot be opened at all (missing disk, no permissions).
    /// The UI then explains the situation instead of showing an empty library that looks like
    /// lost data.
    var serviceError: String?
    private var lastActivationScan = Date.distantPast
    private var lastFullBackupCheck = Date.distantPast
    /// Notices changes made to the library outside Agentbox — a skill edited in an editor, the CLI
    /// writing `catalog.json`, a restored backup — so the window stops showing what the library
    /// looked like when it was opened.
    private let watcher = LibraryWatcher()
    /// Where the history is kept between launches; `nil` keeps it in memory only.
    let historyFile: OperationLogFile?
    /// Opened through `SKILLBOX_HOME`: a folder picked here would be saved for every later launch
    /// while this window keeps the override, so it is refused — as `agentbox library move` does.
    let opensOverriddenLibrary: Bool
    /// Where `Ten Mac` writes. The real home folder; tests pass a temporary one, so a broken guard
    /// can never reach the user's `~/.claude/skills`.
    let userHome: URL
    /// Set once a write of the history failed, so the failure is shown once instead of every time.
    private var historyWriteFailed = false
    private var reloadingFromDisk = false
    var service: SkillboxService?
    /// `root` is only passed by tests and previews, which must never touch the real library. The
    /// app itself opens `SKILLBOX_HOME` when it is set — the same override the CLI honours — and
    /// otherwise the folder in `~/.config/agentbox/root`, shared with the CLI.
    ///
    /// `historyFile` is where the operation history persists. The app uses the standard location;
    /// a model opened on another library — a test, a preview, `SKILLBOX_HOME` — keeps it in memory
    /// unless it passes its own, so a trial run never writes into the user's history.
    init(root: URL? = nil, startsAutomatically: Bool = true, historyFile: URL? = nil, userHome: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.userHome = userHome
        let environmentLibrary = ProcessInfo.processInfo.environment["SKILLBOX_HOME"].map { URL(fileURLWithPath: $0) }
        let override = root ?? environmentLibrary
        opensOverriddenLibrary = root == nil && environmentLibrary != nil
        let history = (historyFile ?? (override == nil ? OperationLogFile.standard : nil)).map(OperationLogFile.init(url:))
        self.historyFile = history
        let loadedHistory = history?.load()
        let defaultPath = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/Skillbox").path
        // An unreadable choice must not open the default folder in its place — that may be another
        // library altogether, and the window would show it as if it were the user's.
        var shared: String?
        var preferenceError: String?
        var replacedChoice: String?
        if override == nil {
            do {
                replacedChoice = try AgentboxRootPreference.adoptLegacyChoice(UserDefaults.standard.string(forKey: "SkillboxLibraryRoot"))
                UserDefaults.standard.removeObject(forKey: "SkillboxLibraryRoot")
                shared = try AgentboxRootPreference.load()?.path
            }
            catch { preferenceError = "Nie można odczytać ani zapisać ~/.config/agentbox/root: \(error.localizedDescription)" }
        }
        rootPath = override?.path ?? shared ?? defaultPath
        if let preferenceError { serviceError = preferenceError }
        else {
            do { service = try SkillboxService(root: URL(fileURLWithPath: rootPath)) }
            catch { serviceError = "Nie można otworzyć biblioteki w \(rootPath): \(error.localizedDescription)" }
        }
        // Off in tests: a live FSEvents stream on the temporary library answers the test's own
        // writes, and its reload lands mid-assertion. `libraryChangedOnDisk` is tested directly.
        if let loadedHistory {
            operationLog = loadedHistory.entries
            if let problem = loadedHistory.problem { operationLog.insert(OperationLogEntry(kind: .error, text: problem), at: 0) }
        }
        if let replacedChoice { record(.success, "Folder biblioteki bierze się teraz tylko z ~/.config/agentbox/root (\(rootPath)); okno używało wcześniej \(replacedChoice)") }
        if startsAutomatically { startWatchingLibrary(); Task { await reload(); await createFullBackupIfDue(); await checkUpdatesInBackgroundIfDue() } }
    }

    private func startWatchingLibrary() {
        guard serviceError == nil else { return }
        // Without the watch the window still works; it just stops noticing outside edits, so say so.
        if !watcher.start(root: URL(fileURLWithPath: rootPath), onChange: { [weak self] in self?.libraryChangedOnDisk() }) {
            record(.error, "Nie można obserwować zmian w \(rootPath); zmiany spoza Agentbox pojawią się po ponownym otwarciu")
        }
    }

    /// Something in the library folder changed. `isWorking` means Agentbox is the one writing, and
    /// that path reloads by itself when it finishes, so answering here would only repeat the work.
    ///
    /// A write of our own whose events arrive after the action already finished still costs one
    /// extra reload. That reload only reads, so the cheap guard is preferred over a timing window
    /// that could swallow a real edit made a moment after the app's own.
    /// Returns whether it started a reload, so the rule can be checked without racing the real
    /// stream — a watch on a live folder answers a test's own writes too.
    @discardableResult
    func libraryChangedOnDisk() -> Bool {
        guard !isWorking, !reloadingFromDisk else { return false }
        reloadingFromDisk = true
        Task { await reload(); reloadingFromDisk = false }
        return true
    }
    // Statuses depend on the exact things reload() refreshes (skills, tags, MCP servers and their
    // tags), so it recomputes them here too. That is the only place callers need to remember to
    // call — a skill tag edit or a new tagged MCP server no longer leaves the Projects tab showing
    // a stale "synced" badge until someone happens to touch a project directly.
    func reload() async {
        do {
            skills = try await service?.listSkills() ?? []
            projects = try await service?.listProjects() ?? []
            storedProjects = try await service?.storedProjects() ?? []
            projectRoots = try await service?.projectRoots() ?? []
            mcp = try await service?.mcpConfiguration() ?? MCPConfiguration()
            docs = try await service?.docsConfiguration() ?? DocsConfiguration()
            claudePluginLibrary = try await service?.libraryClaudePlugins() ?? []
            hookLibrary = try await service?.libraryHooks() ?? []
            selections = try await service?.allSelections() ?? [:]
            enabledTools = try await service?.enabledTools() ?? Tool.allCases
            pruneDrafts()
            if !skills.contains(where: { $0.id == selection }) { selection = skills.first?.id }
            await loadMarkdown()
        } catch { reportError(error) }
        do { unregisteredSkills = try await service?.unregisteredSkills() ?? [] } catch { reportError(error) }
        do { skillTexts = try await service?.skillSearchTexts(reusing: skillTexts) ?? [:] } catch { reportError(error) }
        do { skillOverviews = try await service?.skillOverviews() ?? [:] } catch { reportError(error) }
        // Uses come from seconds of log reading; the statuses below must not wait for them.
        Task { await loadSkillInsights() }
        await scanRoots()
        await loadStatuses()
        generation += 1
    }

    // MARK: Parent folders

    /// Looks for subfolders that appeared in a watched parent folder since it was added. It runs on
    /// every reload, so a project cloned into the folder outside Agentbox shows up on its own
    /// instead of waiting for the user to remember to add it.
    /// A failed scan keeps the folders found last time and says why, instead of hiding the banner.
    func scanRoots() async {
        guard let service else { detectedFolders = []; return }
        do { detectedFolders = try await service.scanProjectRoots() } catch { reportError(error) }
    }
    /// What `Sprawdź stan` does: look at the world again. Statuses alone answered "czy projekty
    /// odpowiadają bibliotece" but never noticed a folder cloned in while Agentbox was open.
    func refreshProjects() async { await scanRoots(); await loadStatuses() }
    /// Repositories are cloned in a terminal, not in Agentbox, so the moment the user comes back to
    /// the app is exactly when a new subfolder should be waiting for them. The scan is a directory
    /// listing per watched folder; the interval only keeps window switching from repeating it.
    func scanRootsOnActivation() async {
        if !projectRoots.isEmpty, Date.now.timeIntervalSince(lastActivationScan) > 5 {
            lastActivationScan = .now
            await scanRoots()
        }
        await createFullBackupIfDue()
        await checkUpdatesInBackgroundIfDue()
    }

    /// The full local backup used to be something the user had to remember to click — the one
    /// mechanism protecting projects and secrets, easy to forget precisely because it never
    /// complains. Coming back to the app is checked at most every few minutes, and a new backup is
    /// made at most once a day; `createFullBackup` prunes old ones, so this never grows unbounded.
    func createFullBackupIfDue(now: Date = .now, enabled: Bool? = nil) async {
        guard now.timeIntervalSince(lastFullBackupCheck) > 300, !isWorking else { return }
        lastFullBackupCheck = now
        guard enabled ?? (UserDefaults.standard.object(forKey: "AgentboxAutoBackup") == nil || UserDefaults.standard.bool(forKey: "AgentboxAutoBackup")) else { return }
        guard let service else { return }
        do {
            fullBackups = try await service.fullBackups()
            // A damaged backup is listed, but it is not a backup to rely on.
            guard (fullBackups.first { $0.problem == nil }?.createdAt ?? .distantPast) < now.addingTimeInterval(-86400) else { return }
            let backup = try await service.createFullBackup(applicationVersion: AppVersion.short)
            fullBackups = try await service.fullBackups()
            automaticBackupError = nil
            record(.success, "Automatyczny pełny backup: \(backup.name)")
        } catch {
            automaticBackupError = "Automatyczny backup nie powiódł się: \(error.localizedDescription)"
            record(.error, "Automatyczny backup nie powiódł się: \(error.localizedDescription)")
        }
    }
    func root(for project: Project) -> ProjectRoot? { project.rootID.flatMap { id in projectRoots.first { $0.id == id } } }
    func storedProject(id: UUID) -> Project? { storedProjects.first { $0.id == id } }
    @discardableResult
    func addBatch(_ request: BatchProjectRequest) async -> Bool {
        await performing {
            _ = try await self.requireService().addProjectRoot(request.root, folders: request.folders, selection: request.selection, manageGitignore: request.manageGitignore, treatingExistingAsKnown: request.treatingExistingAsKnown)
            self.message = "Dodano folder \(request.root.name) i \(PolishNoun.project(request.folders.count))"
        }
    }
    @discardableResult
    func saveRoot(_ root: ProjectRoot) async -> Bool { await performing { try await self.requireService().updateProjectRoot(root); self.message = "Zapisano folder \(root.name)" } }
    func deleteRoot(_ root: ProjectRoot) async { await perform { try await self.requireService().deleteProjectRoot(id: root.id); self.message = "Folder \(root.name) przestał być grupą; projekty zachowały własne ustawienia" } }
    func clearIgnoredFolders(_ root: ProjectRoot) async { await perform { try await self.requireService().clearIgnoredFolders(rootID: root.id); self.message = "Wyczyszczono pominięte podfoldery w \(root.name)" } }
    @discardableResult
    func ignoreDetected(_ folders: [DetectedProjectFolder]) async -> Bool { await performing { try await self.requireService().ignoreDetectedFolders(folders); self.message = "Pominięto \(PolishNoun.subfolder(folders.count))" } }
    /// Adds the detected subfolders and returns the new projects, or `nil` when nothing was added.
    /// Synchronizing them is a separate step through the usual preview, so the user sees the exact
    /// paths and changes first, and a failed project is reported as a failure.
    @discardableResult
    func addDetected(_ folders: [DetectedProjectFolder]) async -> [Project]? {
        var added: [Project] = []
        let succeeded = await performing {
            added = try await self.requireService().addDetectedFolders(folders)
            self.message = "Dodano \(PolishNoun.project(added.count))"
        }
        return succeeded ? added : nil
    }
    /// Which skill `markdown` belongs to. The selection changes at once while the text arrives later,
    /// so without this the editor could open — and save — one skill's text under another's name.
    var markdownSkillID: String?
    /// What the skill in `markdownSkillID` carries besides `SKILL.md`; loaded and cleared with it.
    var skillFiles: [SkillFile] = []
    /// Only the answer for the skill still selected lands. Clicking through the list starts several
    /// reads, and they do not have to finish in order. A read that fails leaves no text to edit,
    /// instead of an empty one that saving would write over the real file.
    func loadMarkdown() async {
        guard let id = selection else { markdown = ""; markdownSkillID = nil; skillFiles = []; return }
        do {
            let text = try await requireService().skillMarkdown(skillID: id)
            let files = try await requireService().skillFiles(skillID: id)
            guard selection == id else { return }
            markdown = text; markdownSkillID = id; skillFiles = files
        } catch {
            guard selection == id else { return }
            markdown = ""; markdownSkillID = nil; skillFiles = []
            reportError(error)
        }
    }
    func addLocal(_ url: URL) async { await perform { _ = try await self.requireService().addLocal(path: url.path); self.message = "Dodano skill z dysku" } }
    @discardableResult
    func createSkill(_ draft: NewSkillDraft) async -> Bool {
        await performing {
            let skill = try await self.requireService().createSkill(id: draft.id, name: draft.name, description: draft.description, content: draft.content, tags: draft.tags, attachments: draft.attachments)
            self.selection = skill.id
            self.message = "Utworzono skill \(draft.id)"
        }
    }
    @discardableResult
    func addGit(_ url: String, subpath: String) async -> Bool { await performing {
        let urls = url.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        var imported: [String] = []; var skipped: [SkippedSkill] = []
        for item in urls { let result = try await self.requireService().addGitCollection(url: item, subpath: subpath.isEmpty ? nil : subpath); imported += result.imported.map(\.id); skipped += result.skipped }
        let count = imported.count
        self.message = (skipped.isEmpty ? "Zaimportowano \(PolishNoun.skill(count))" : "Zaimportowano \(PolishNoun.skill(count)), pominięto \(skipped.count): " + skipped.map { "\($0.id) (\($0.reason))" }.joined(separator: "; "))
            + (await self.auditNote(imported))
    } }
    /// A warning to append when skills just added or updated contain suspicious patterns. A failed
    /// audit is said, not hidden: the skills are in the library either way.
    private func auditNote(_ ids: [String]) async -> String {
        guard !ids.isEmpty, let service else { return "" }
        do {
            let findings = try await service.auditSkills(ids: ids)
            guard !findings.isEmpty else { return "" }
            let skills = Set(findings.map(\.skill)).sorted()
            return ". Audyt: \(findings.count) podejrzanych miejsc w \(skills.joined(separator: ", ")) — sprawdź: agentbox audit \(skills.joined(separator: " "))"
        } catch { return ". Audyt się nie udał: \(error.localizedDescription)" }
    }
    func checkUpdates() async { await prepareUpdateReview() }
    func update(_ id: String) async { await prepareUpdateReview(ids: [id]) }
    func updateAllAvailable() async { await prepareUpdateReview(ids: updateAvailable.sorted()) }

    /// `overwrite` drops the library's own edits of the named skills — the answer to a conflict.
    func prepareUpdateReview(ids: [String]? = nil, synchronizing: Bool = false, overwrite: Bool = false) async {
        isWorking = true
        defer { isWorking = false }
        do {
            guard let service else { throw SkillboxError.commandFailed("Brak usługi") }
            let plan = try await service.previewSkillUpdates(ids: ids, overwrite: overwrite)
            if ids == nil { updateAvailable = Set(plan.updates.map(\.id)); upstreamPending = plan.newUpstream }
            else { updateAvailable.subtract(plan.unchanged); updateAvailable.formUnion(plan.updates.map(\.id)) }
            hasCheckedUpdates = true
            reviewIncludesSync = synchronizing
            updateReview = plan
            if !plan.failed.isEmpty {
                message = "Nie udało się sprawdzić: " + plan.failed.map { "\($0.id): \($0.reason)" }.joined(separator: "; ")
                record(.error, message)
            }
        } catch { reportError(error) }
    }

    func acceptSkillUpdates(_ plan: SkillUpdatePlan, selected: Set<String>, synchronizing: Bool) async -> Bool {
        isWorking = true
        defer { isWorking = false; progress = nil }
        do {
            guard let service else { throw SkillboxError.commandFailed("Brak usługi") }
            guard selected.isSubset(of: Set(plan.updates.map(\.id))) else { throw SkillboxError.invalidSkill("wybór nie należy do podglądu") }
            let accepted = plan.updates.filter { selected.contains($0.id) }
            let updated = try await service.applySkillUpdates(accepted, applicationVersion: AppVersion.short)
            updateAvailable.subtract(updated.map(\.id))
            updateAvailable.subtract(plan.unchanged)
            // What the sheet showed as new in the repositories has been seen, as `agentbox update` records it.
            try await service.recordUpstream(plan.scans, markingNewAsSeen: true)
            upstreamPending.removeAll { plan.newUpstream.contains($0) }
            let postponed = plan.updates.count - updated.count
            let summary = "Zaktualizowano \(PolishNoun.skill(updated.count))" + (postponed > 0 ? ", odłożono \(postponed)" : "")
            if synchronizing {
                // Its own entry only here, before a step that can still fail: a failed
                // synchronization must not hide that the library has already changed.
                record(.success, summary)
                if accepted.isEmpty { _ = try await service.createFullBackup(applicationVersion: AppVersion.short) }
                let outcomes = try await service.syncAllProjectsTransactions(progress: progressHandler)
                let problems = Self.problems(in: outcomes)
                guard problems.isEmpty else { throw SkillboxError.commandFailed(problems.joined(separator: "; ")) }
                let plugins = try await service.updateClaudePlugins()
                message = summary + " i zsynchronizowano projekty" + (plugins.isEmpty ? "" : "\nPluginy Claude (uruchom Claude Code ponownie):\n" + plugins.joined(separator: "\n"))
            } else { message = summary + ". Projekty można teraz zsynchronizować." }
            record(.success, message)
            await reload(); await loadFullBackups()
            updateReview = nil
            return true
        } catch {
            await reload(); await loadFullBackups()
            reportError(error)
            return false
        }
    }
    func saveSkillMarkdown(_ id: String, content: String) async -> Bool {
        isWorking = true; defer { isWorking = false }
        do {
            try await requireService().saveSkillMarkdown(skillID: id, content: content)
            message = "Zapisano \(id)"; record(.success, message)
            await reload(); return true
        } catch { message = error.localizedDescription; record(.error, message); return false }
    }
    @discardableResult
    func tagSummaries() async throws -> [TagSummary] { try await requireService().tagSummaries() }
    /// Renames a tag in the whole library — entries and the places attaching by it — as one save.
    @discardableResult
    func renameTag(_ old: String, to new: String) async -> Bool {
        await performing {
            let changed = try await self.requireService().renameTag(old, to: new)
            self.message = "Zmieniono #\(old) na #\(changed.name) (\(TagManagerView.scope(changed)))"
        }
    }
    func addSkillFiles(_ id: String, files: [URL], replacing: Bool = false) async -> Bool { await performing { try await self.requireService().addSkillFiles(skillID: id, files: files, replacing: replacing); self.message = "Dodano do \(id): \(files.map(\.lastPathComponent).joined(separator: ", "))" } }
    func saveTags(_ id: String, text: String) async { await perform { try await self.requireService().setTags(skillID: id, tags: Self.csv(text)); self.message = "Zapisano tagi" } }
    @discardableResult
    func addTags(_ ids: Set<String>, text: String) async -> Bool { await performing { try await self.requireService().addTags(skillIDs: Array(ids), tags: Self.csv(text)); self.message = "Dodano tagi do \(PolishNoun.skillGenitive(ids.count))" } }
    func deleteSkill(_ id: String) async { await perform { try await self.requireService().deleteSkill(skillID: id); if self.selection == id { self.selection = nil; self.markdown = "" }; self.updateAvailable.remove(id); self.message = "Usunięto skill \(id)" } }
    func deleteSkills(_ ids: Set<String>) async {
        await perform {
            try await self.requireService().deleteSkills(skillIDs: Array(ids))
            if let selection = self.selection, ids.contains(selection) { self.selection = nil; self.markdown = "" }
            self.updateAvailable.subtract(ids)
            self.message = "Usunięto \(PolishNoun.skill(ids.count))"
        }
    }
    func claudePlugins(for project: Project) async throws -> [ClaudePlugin] {
        guard let service else { throw SkillboxError.commandFailed("Brak usługi") }
        return try await service.claudePlugins(projectPath: project.path)
    }
    func addLibraryClaudePlugin(_ plugin: ClaudePluginDefinition) async -> Bool { await performing { try await self.requireService().addLibraryClaudePlugin(plugin); self.message = "Dodano plugin Claude do biblioteki" } }
    func updateLibraryClaudePlugin(_ plugin: ClaudePluginDefinition) async -> Bool { await performing { try await self.requireService().updateLibraryClaudePlugin(plugin); self.message = "Zapisano plugin \(plugin.name)" } }
    func deleteLibraryClaudePlugin(_ plugin: ClaudePluginDefinition) async { await perform { try await self.requireService().deleteLibraryClaudePlugin(id: plugin.id); self.message = "Usunięto plugin \(plugin.name) z biblioteki" } }
    func updateClaudePlugins(_ ids: [UUID]? = nil) async {
        await perform {
            let lines = try await self.requireService().updateClaudePlugins(ids: ids)
            self.message = lines.isEmpty ? "Żaden wybrany plugin nie jest zainstalowany w projektach" : (["Zaktualizowano pluginy (uruchom Claude Code ponownie):"] + lines).joined(separator: "\n")
        }
    }
    /// The editor waits on this and stays open with the reason when the library refuses the hook.
    func saveHook(_ hook: HookDefinition) async -> Bool {
        let isNew = !hookLibrary.contains { $0.id == hook.id }
        let previous = hookLibrary.first { $0.id == hook.id }?.name
        return await performing {
            let saved = try await self.requireService().saveHook(hook)
            // A result about the old command would vouch for the new one.
            if let previous { self.hookCheck[previous] = nil }
            self.message = isNew ? "Dodano hook \(saved.name)" : "Zapisano hook \(saved.name)"
        }
    }
    func deleteHooks(_ ids: Set<UUID>) async {
        await perform { try await self.requireService().deleteHooks(ids: Array(ids)); self.message = "Usunięto \(PolishNoun.hook(ids.count)) z biblioteki" }
    }
    func deleteLibraryClaudePlugins(_ ids: Set<UUID>) async { await perform { let plugins = try await self.requireService().deleteLibraryClaudePlugins(ids: Array(ids)); try self.report(plugins, "Usunięto \(PolishNoun.plugin(ids.count)) z biblioteki") } }
    @discardableResult
    func addProject(_ project: Project, selection: AttachmentSelection) async -> Bool { await performing { _ = try await self.requireService().addProject(project, selection: selection); self.message = "Dodano projekt" } }
    /// Name and folder only; everything else about the project stays as it is stored.
    @discardableResult
    func renameProject(_ project: Project) async -> Bool { await performing { try await self.requireService().updateProject(id: project.id, name: project.name, path: project.path); self.message = "Zapisano projekt" } }

    // MARK: Unsaved choices

    /// What the inspector's form changed and has not saved yet. Kept here rather than in the view,
    /// so looking at another tab or project does not throw it away, and kept as a *change*: the
    /// stored choice can move on underneath — the CLI, another window — and both edits survive.
    struct AttachmentDraft: Equatable {
        var patch = SkillboxService.SelectionPatch()
        var manageGitignore: Bool?
    }
    private(set) var drafts: [SelectionTarget: AttachmentDraft] = [:]

    func isDirty(_ target: SelectionTarget) -> Bool { drafts[target] != nil }
    /// The stored choice with the unsaved change applied: what the form shows.
    func draftSelection(for target: SelectionTarget) -> AttachmentSelection {
        let stored = selection(for: target)
        return drafts[target].map { $0.patch.applied(to: stored) } ?? stored
    }
    func draftGitignore(for id: UUID) -> Bool {
        drafts[.project(id)]?.manageGitignore ?? storedProject(id: id)?.manageGitignore ?? false
    }
    func edit(_ target: SelectionTarget, to edited: AttachmentSelection) {
        setDraft(target) { $0.patch = SkillboxService.SelectionPatch(from: self.selection(for: target), to: edited) }
    }
    func editGitignore(_ id: UUID, to value: Bool) {
        let stored = storedProject(id: id)?.manageGitignore ?? false
        setDraft(.project(id)) { $0.manageGitignore = value == stored ? nil : value }
    }
    private func setDraft(_ target: SelectionTarget, _ change: (inout AttachmentDraft) -> Void) {
        var draft = drafts[target] ?? AttachmentDraft()
        change(&draft)
        drafts[target] = draft == AttachmentDraft() ? nil : draft
    }
    func discardDraft(_ target: SelectionTarget) { drafts[target] = nil }
    /// Ticked items removed from the library since, and drafts of projects that are gone, have
    /// nothing left to save.
    private func pruneDrafts() {
        for (target, value) in drafts {
            if case .project(let id) = target, storedProject(id: id) == nil { drafts[target] = nil; continue }
            var draft = value
            draft.patch.addedSkillIDs.removeAll { id in !skills.contains { $0.id == id } }
            draft.patch.addedServerIDs.removeAll { id in !mcp.servers.contains { $0.id == id } }
            draft.patch.addedClaudePluginIDs.removeAll { id in !claudePluginLibrary.contains { $0.id == id } }
            draft.patch.addedHookIDs.removeAll { id in !hookLibrary.contains { $0.id == id } }
            if let chosen = draft.patch.docIDs, chosen.contains(where: { id in !docs.docs.contains { $0.id == id } }) { draft.patch.docIDs = nil }
            drafts[target] = draft == AttachmentDraft() ? nil : draft
        }
    }
    /// The inspector's save. The form stays dirty when it fails.
    @discardableResult
    func saveDraft(_ target: SelectionTarget, named name: String) async -> Bool {
        guard let draft = drafts[target] else { return true }
        return await performing {
            try await self.requireService().updateSelection(draft.patch, for: target, manageGitignore: draft.manageGitignore)
            // Only what was saved goes: a box ticked while the save was running stays unsaved.
            if self.drafts[target] == draft { self.drafts[target] = nil }
            self.message = "Zapisano ustawienia: \(name)"
        }
    }
    /// Where the bulk edit form starts: what every selected project already has.
    func bulkEditStart(for projects: [Project]) -> AttachmentSelection {
        SkillboxService.commonSelection(projects.map { selection(for: .project($0.id)) })
    }
    /// The bulk edit: one save, and each selected project gets only what the form changed against
    /// `start` — the rest of its own choice stays. `manageGitignore` is `nil` when left untouched.
    @discardableResult
    func saveBulkEdit(from start: AttachmentSelection, to edited: AttachmentSelection, manageGitignore: Bool?, for projects: [Project]) async -> Bool {
        await performing {
            let patch = SkillboxService.SelectionPatch(from: start, to: edited)
            try await self.requireService().updateSelections(patch, forProjects: projects.map(\.id), manageGitignore: manageGitignore)
            self.message = patch.isEmpty && manageGitignore == nil ? "Bez zmian w zaznaczonych projektach" : "Zapisano zmianę dla \(PolishNoun.projectGenitive(projects.count))"
        }
    }
    /// The state already loaded here, in the shape the core expects. Rebuilding it costs nothing and
    /// lets the whole app answer "what is attached to this place" through the very same code a sync
    /// runs, instead of six accessors that each reimplemented the inheritance rule.
    private var localConfiguration: LocalConfiguration {
        var config = LocalConfiguration()
        config.projects = storedProjects
        config.projectRoots = projectRoots
        config.selections = selections
        return config
    }

    /// What is attached to a place. A project's own record, or this Mac's.
    func selection(for target: SelectionTarget) -> AttachmentSelection {
        SkillboxService.selection(for: target, config: localConfiguration)
    }

    @discardableResult
    func setEnabledTools(_ tools: [Tool], cleaning: Bool = false) async -> Bool {
        let saved = await performing { try await self.requireService().setEnabledTools(tools); self.message = "Używane narzędzia: \(Tool.allCases.filter(tools.contains).map { $0.rawValue.capitalized }.joined(separator: ", "))" }
        guard saved, cleaning else { return saved }
        return await cleanDisabledTools()
    }
    /// A project that could not be cleaned is an error naming it, not a smaller success.
    @discardableResult
    func cleanDisabledTools() async -> Bool {
        await performing {
            let result = try await self.requireService().cleanDisabledTools()
            let cleaned = result.cleaned.isEmpty ? "Projekty nie mają plików wyłączonych narzędzi do usunięcia" : "Usunięto pliki wyłączonych narzędzi z: \(result.cleaned.map(\.project).joined(separator: ", "))"
            guard result.failed.isEmpty else {
                if !result.cleaned.isEmpty { self.record(.success, cleaned) }
                throw SkillboxError.commandFailed(result.failed.map { "\($0.project): \($0.reason)" }.joined(separator: "; "))
            }
            self.message = cleaned
        }
    }
    private func requireService() throws -> SkillboxService {
        guard let service else { throw SkillboxError.commandFailed("Brak usługi") }
        return service
    }
    func deleteProject(_ project: Project, removingFiles: Bool) async {
        await perform {
            if removingFiles {
                let removed = try await self.requireService().unsyncProject(id: project.id)
                let plugins = try await self.requireService().deleteProject(id: project.id)
                try self.report(plugins, "Usunięto projekt \(project.name) i \(PolishNoun.item(removed.count)) z jego folderu")
            } else {
                let plugins = try await self.requireService().deleteProject(id: project.id)
                try self.report(plugins, "Usunięto projekt \(project.name) z Agentbox; pliki w jego folderze zostały bez zmian")
            }
        }
    }
    /// Several projects as one action: one message, one entry in history and — without files — one
    /// recovery snapshot. With files, each project is cleaned first; a failure stops before anything
    /// is forgotten, so a project whose files were not cleaned is never dropped from the library.
    func deleteProjects(_ projects: [Project], removingFiles: Bool) async {
        await perform {
            let service = try self.requireService()
            var removed = 0
            if removingFiles { for project in projects { removed += try await service.unsyncProject(id: project.id).count } }
            let plugins = try await service.deleteProjects(ids: projects.map(\.id))
            try self.report(plugins, removingFiles ? "Usunięto \(PolishNoun.project(projects.count)) i \(PolishNoun.item(removed)) z ich folderów" : "Usunięto z Agentbox: \(PolishNoun.project(projects.count)); pliki w ich folderach zostały bez zmian")
        }
    }
    /// The removal already happened, so it is recorded as done; a plugin Claude Code refused to
    /// uninstall is then the error the user sees, as in `cleanDisabledTools`.
    private func report(_ plugins: ClaudePluginRemoval, _ done: String) throws {
        let message = done + (plugins.removed.isEmpty ? "" : "; odinstalowano pluginy: \(plugins.removed.map(\.plugin).joined(separator: ", "))")
        guard plugins.failed.isEmpty else {
            record(.success, message)
            throw SkillboxError.commandFailed("Nie odinstalowano pluginów — " + plugins.failed.map { "\($0.project): \($0.reason)" }.joined(separator: "; "))
        }
        self.message = message
    }
    /// Read from disk, not from the last status check: what a synchronization is about to leave out.
    func projectsWithoutFolder(in ids: Set<UUID>?) async -> [Project] {
        do { return try await requireService().projectsWithoutFolder().filter { ids?.contains($0.id) ?? true } }
        catch { reportError(error); return [] }
    }
    /// Projects the last status check found without a folder; the service re-checks the disk itself.
    var missingProjects: [Project] { projects.filter { statuses[$0.id]?.state == .missing } }
    /// What the sidebar counts next to `Projekty`: projects with changes waiting and those with a
    /// problem, so a library change that leaves projects out of date is noticed without the table.
    var projectAttention: (pending: Int, problems: Int) {
        statuses.values.reduce(into: (0, 0)) { result, status in
            switch status.state {
            case .synced: break
            case .pending: result.0 += 1
            case .blocked, .missing: result.1 += 1
            }
        }
    }
    func deleteMissingProjects() async {
        await perform {
            let removed = try await self.requireService().deleteMissingProjects()
            self.message = removed.isEmpty ? "Wszystkie foldery projektów istnieją; nic nie usunięto" : "Usunięto z Agentbox projekty bez folderu: \(removed.map(\.name).joined(separator: ", "))"
        }
    }
    func loadStatuses() async {
        isCheckingStatuses = true; defer { isCheckingStatuses = false; progress = nil }
        guard let service else { return }
        do { statuses = Dictionary(uniqueKeysWithValues: try await service.projectStatuses(progress: progressHandler).map { ($0.projectID, $0) }) }
        catch { reportError(error) }
        await loadGlobalState()
    }
    func loadGlobalState() async {
        guard let service else { return }
        do { globalState = Self.globalState(try await service.previewGlobalSync(), docs: try await service.previewGlobalDocs(), hooks: try await service.previewGlobalHooks()) }
        catch { globalState = .blocked(error.localizedDescription) }
    }
    /// The Mac's row reads like a project's: changes waiting, or up to date. No previews means no
    /// client is ticked and nothing Agentbox wrote is left behind — there is nothing to report.
    /// A document counts once per client file it adds, rewrites or removes.
    static func globalState(_ previews: [SkillSyncPreview], docs: [GlobalDocPreview] = [], hooks: [HookPreview] = []) -> ProjectStatus.State? {
        guard !previews.isEmpty || !docs.isEmpty || !hooks.isEmpty else { return nil }
        let changedDocs = docs.filter(\.changed), changedHooks = hooks.filter(\.changed)
        let added = previews.reduce(0) { $0 + $1.added.count } + changedDocs.reduce(0) { $0 + $1.added.count } + changedHooks.reduce(0) { $0 + $1.added.count }
        // A hook file edited by hand names no hook as updated; it still counts once.
        let updated = previews.reduce(0) { $0 + $1.updated.count } + changedDocs.count { $0.updated }
            + changedHooks.reduce(0) { $0 + max($1.updated.count, $1.added.isEmpty && $1.removed.isEmpty ? 1 : 0) }
        let removed = previews.reduce(0) { $0 + $1.removed.count } + changedDocs.count { $0.added.isEmpty && !$0.removed.isEmpty } + changedHooks.reduce(0) { $0 + $1.removed.count }
        return added + updated + removed == 0 ? .synced : .pending(added: added, outdated: updated, removed: removed)
    }
    func unsyncProject(_ project: Project) async {
        await perform { let removed = try await self.requireService().unsyncProject(id: project.id); self.message = "Usunięto \(PolishNoun.item(removed.count)) z \(project.name)" }
    }
    func adoptableSkills(_ project: Project) async throws -> [AdoptableSkill] {
        guard let service else { throw SkillboxError.commandFailed("Brak usługi") }
        return try await service.adoptableSkills(projectID: project.id)
    }
    /// Skills this project changed since its last synchronization — the ones it has to offer back.
    func driftedSkills(_ project: Project) async throws -> [DriftedSkill] {
        guard let service else { throw SkillboxError.commandFailed("Brak usługi") }
        return try await service.driftedSkills(projectID: project.id)
    }

    /// Skills changed in this Mac's user directories since the last global sync.
    func driftedGlobalSkills() async throws -> [DriftedSkill] { try await requireService().driftedGlobalSkills() }

    @discardableResult
    func adoptGlobalChanges(_ changes: [DriftedSkill]) async -> Bool {
        await performing { let updated = try await self.requireService().adoptSkillChanges(changes); self.message = "Przejęto zmiany z Tego Maca: \(updated.map(\.id).joined(separator: ", "))" }
    }

    /// Both halves of "przejmij z projektu" as one action, so the sheet reports one result and the
    /// library takes one recovery snapshot for what the user thinks of as a single decision.
    @discardableResult
    func adoptFromProject(newSkills: [AdoptableSkill], changes: [DriftedSkill]) async -> Bool {
        await performing {
            var parts: [String] = []
            if !newSkills.isEmpty {
                let adopted = try await self.requireService().adoptSkills(newSkills)
                parts.append("przejęto \(adopted.count) nowych skilli")
            }
            if !changes.isEmpty {
                let updated = try await self.requireService().adoptSkillChanges(changes)
                parts.append("zaktualizowano z projektu \(updated.count)")
            }
            self.message = parts.isEmpty ? "Nic nie wybrano" : parts.joined(separator: ", ").prefix(1).uppercased() + parts.joined(separator: ", ").dropFirst()
        }
    }

    /// Registers the library folders that can be registered as they are. The ones with a problem
    /// stay in the banner with their reason, so nothing is left out without a word.
    func registerUnregisteredSkills() async {
        let ids = unregisteredSkills.filter { $0.problem == nil }.map(\.id)
        guard !ids.isEmpty else { return }
        await perform { let added = try await self.requireService().registerUnregisteredSkills(ids); self.message = "Dodano do biblioteki: \(added.map(\.id).joined(separator: ", "))" }
    }
    func assignments(_ item: LibraryItemReference) -> Set<SelectionTarget> {
        item.targets(in: localConfiguration)
    }

    func impact(_ item: LibraryItemReference, targets: Set<SelectionTarget>? = nil) -> String {
        var current: MCPServer?
        if case .server(let id) = item { current = mcp.servers.first { $0.id == id } }
        var tools = enabledTools
        if case .hook(let id) = item, let hook = hookLibrary.first(where: { $0.id == id }) { tools = tools.filter(hook.tools.contains) }
        return item.impact(targets: targets ?? assignments(item), tools: tools, server: current)
    }

    func saveAssignments(_ item: LibraryItemReference, from start: Set<SelectionTarget>, to chosen: Set<SelectionTarget>, replace: Bool = false) async -> Bool {
        await performing {
            try await self.requireService().assign(item, adding: chosen.subtracting(start), removing: start.subtracting(chosen), replacingDocuments: replace)
            self.message = "Zapisano przypisania. Zsynchronizuj zmienione miejsca."
        }
    }

    /// Where a library item actually lands. Read on demand — a confirmation dialog asking "usunąć?"
    /// without saying what it will reach is a question asked in the dark.
    func usage(ofSkill id: String) async -> UsageReport { await usageReport { try await self.requireService().usage(ofSkill: id) } }
    func usage(ofServer id: UUID) async -> UsageReport { await usageReport { try await self.requireService().usage(ofServer: id) } }
    func usage(ofDoc id: String) async -> UsageReport { await usageReport { try await self.requireService().usage(ofDoc: id) } }
    func usage(ofPlugin id: UUID) async -> UsageReport { await usageReport { try await self.requireService().usage(ofPlugin: id) } }
    func usage(ofHook id: UUID) async -> UsageReport { await usageReport { try await self.requireService().usage(ofHook: id) } }
    private func usageReport(_ load: () async throws -> UsageReport) async -> UsageReport {
        do { return try await load() } catch { return UsageReport(failure: error.localizedDescription) }
    }

    func loadFullBackups() async { do { fullBackups = try await service?.fullBackups() ?? [] } catch { reportError(error) } }
    func loadTrash() async { do { trashedSkills = try await service?.trashedSkills() ?? [] } catch { reportError(error) } }
    func restoreTrashed(_ item: TrashedSkill) async {
        await perform { let skill = try await self.requireService().restoreTrashedSkill(item.entry); self.message = "Przywrócono skill \(skill.id). Przypisz go ponownie do projektów." }
        await loadTrash()
    }
    func emptyTrash() async {
        await perform { let count = try await self.requireService().emptyTrash(); self.message = "Opróżniono kosz: \(PolishNoun.skill(count))" }
        await loadTrash()
    }
    @discardableResult
    func createFullBackup(named label: String = "") async -> Bool { let created = await performing { guard let service = self.service else { throw SkillboxError.commandFailed("Brak usługi") }; let backup = try await service.createFullBackup(applicationVersion: AppVersion.short, label: label.isEmpty ? nil : label); self.message = "Utworzono pełny backup: \(backup.name)" }; await loadFullBackups(); return created }
    func restoreFullBackup(_ backup: FullBackupInfo) async { await perform { try await self.requireService().restoreFullBackup(named: backup.name); self.message = "Przywrócono pełny backup: \(backup.name)" }; await loadFullBackups() }
    func deleteFullBackup(_ backup: FullBackupInfo) async { await perform { try await self.requireService().deleteFullBackup(named: backup.name); self.message = "Usunięto pełny backup: \(backup.name)" }; await loadFullBackups() }
    func exportLibrary(_ selection: LibraryTransferSelection, to url: URL) async -> Bool {
        await performing {
            try await self.requireService().exportLibrary(selection, to: url, applicationVersion: AppVersion.short)
            self.message = "Wyeksportowano do \(url.lastPathComponent): " + [PolishNoun.skill(selection.skills.count), PolishNoun.server(selection.servers.count), PolishNoun.document(selection.docs.count), PolishNoun.plugin(selection.plugins.count)].joined(separator: ", ")
        }
    }
    /// What an export file holds; `nil` after reporting why it cannot be read.
    func inspectLibraryExport(_ url: URL) async -> LibraryExportContents? {
        do { return try await requireService().inspectLibraryExport(at: url) } catch { reportError(error); return nil }
    }
    /// A ticked item the library already has was ticked on purpose, so it is replaced.
    func importLibrary(from url: URL, selection: LibraryTransferSelection) async -> Bool {
        await performing {
            let result = try await self.requireService().importLibrary(from: url, selection: selection, replacingExisting: true)
            self.message = "Zaimportowano z \(url.lastPathComponent): dodano \(PolishNoun.item(result.added.count)), zastąpiono \(PolishNoun.item(result.replaced.count)). Przypisz je do projektów i zsynchronizuj."
        }
    }
    func loadRecovery() async { do { librarySnapshots = try await service?.librarySnapshots() ?? [] } catch { reportError(error) } }
    func restoreLibrary(_ snapshot: LibrarySnapshot) async { await perform { let files = try await self.requireService().restoreLibrarySnapshot(named: snapshot.name); self.message = "Przywrócono snapshot biblioteki: \(files.joined(separator: ", "))" }; await loadRecovery() }
    func moveMCPValue(_ server: MCPServer, key: String, variable: String) async -> Bool {
        await performing {
            try SkillboxService.requireUserDirectoriesWritable(libraryOverridden: self.opensOverriddenLibrary)
            let moved = try await self.requireService().moveMCPValueToEnvironment(serverName: server.name, key: key, variable: variable, expected: server, home: self.userHome)
            self.mcpCheck[server.name] = nil
            self.message = "Zapisano \(moved.variable) w \(moved.file.path). Udostępnij zmienną klientom przed synchronizacją."
        }
    }

    /// Throws rather than answering `[]`: saving the form rebuilds every variable and header from
    /// this list, so an empty list after a failed read would have erased them.
    func managedFields(for server: MCPServer) async throws -> [MCPManagedField] { try await requireService().managedFields(serverID: server.id) }
    func saveMCPServer(_ server: MCPServer, fields: [MCPManagedField]) async -> Bool {
        isWorking = true; defer { isWorking = false }
        do {
            try await requireService().saveMCPServer(server, managedFields: fields)
            message = "Zapisano serwer MCP"; record(.success, message); await reload(); return true
        } catch { message = error.localizedDescription; record(.error, message); await reload(); return false }
    }
    func duplicateMCPServer(_ server: MCPServer, name: String) async -> Bool {
        isWorking = true; defer { isWorking = false }
        do {
            _ = try await requireService().duplicateMCPServer(id: server.id, name: name)
            message = "Utworzono kopię serwera MCP"; record(.success, message); await reload(); return true
        } catch { message = error.localizedDescription; record(.error, message); await reload(); return false }
    }
    func deleteMCPServer(_ id: UUID) async { await perform { try await self.requireService().deleteMCPServer(id: id); self.message = "Usunięto serwer MCP" } }
    func deleteMCPServers(_ ids: Set<UUID>) async { await perform { try await self.requireService().deleteMCPServers(ids: Array(ids)); self.message = "Usunięto \(PolishNoun.server(ids.count))" } }
    @discardableResult
    func addMCPServerTags(_ ids: Set<UUID>, text: String) async -> Bool { await performing { try await self.requireService().addMCPServerTags(serverIDs: Array(ids), tags: Self.csv(text)); self.message = "Dodano tagi do \(PolishNoun.serverGenitive(ids.count))" } }
    func exportMCPServerJSON(_ id: UUID) async throws -> String { try await requireService().exportMCPServerJSON(id) }
    func mcpServerDraftJSON(_ server: MCPServer, fields: [MCPManagedField]) async throws -> String { try await requireService().mcpServerDraftJSON(server, fields: fields) }
    func mcpServerDraft(fromJSON json: String, name: String) async throws -> (server: MCPServer, fields: [MCPManagedField]) { try await requireService().mcpServerDraft(fromJSON: json, name: name) }
    /// Throws instead of answering "": an empty editor would look like a library without servers.
    func updateMCPServerJSON(_ id: UUID, name: String, json: String, enabled: Bool, tags: [String]) async -> Bool {
        isWorking = true; defer { isWorking = false }
        do {
            _ = try await requireService().updateMCPServerJSON(id, name: name, json: json, enabled: enabled, tags: tags)
            message = "Zapisano serwer MCP"; record(.success, message); await reload(); return true
        } catch { message = error.localizedDescription; record(.error, message); await reload(); return false }
    }
    func createDoc(id: String, name: String, tags: [String], content: String) async -> Bool {
        isWorking = true; defer { isWorking = false }
        do {
            let doc = try await requireService().createDoc(id: id, name: name, tags: tags, content: content)
            selection = nil; message = "Utworzono dokument \(doc.id)"
            record(.success, message); await reload(); return true
        } catch { message = error.localizedDescription; record(.error, message); return false }
    }
    func saveDocContent(_ id: String, name: String, content: String) async -> Bool {
        isWorking = true; defer { isWorking = false }
        do {
            try await requireService().saveDocContent(docID: id, name: name, content: content)
            message = "Zapisano \(id)"; record(.success, message); await reload(); return true
        } catch { message = error.localizedDescription; record(.error, message); return false }
    }
    func saveDocTags(_ id: String, text: String) async { await perform { try await self.requireService().setDocTags(docID: id, tags: Self.csv(text)); self.message = "Zapisano tagi" } }
    @discardableResult
    func addDocTags(_ ids: Set<String>, text: String) async -> Bool { await performing { try await self.requireService().addDocTags(docIDs: Array(ids), tags: Self.csv(text)); self.message = "Dodano tagi do \(PolishNoun.documentGenitive(ids.count))" } }
    func deleteDoc(_ id: String) async { await perform { try await self.requireService().deleteDoc(id: id); self.message = "Usunięto dokument \(id)" } }
    func deleteDocs(_ ids: Set<String>) async { await perform { try await self.requireService().deleteDocs(ids: Array(ids)); self.message = "Usunięto \(PolishNoun.document(ids.count))" } }
    func previewMCP(_ project: Project) async throws -> [MCPPreview] { try await requireService().previewMCP(projectID: project.id) }
    func previewProjectSync(_ project: Project) async throws -> ProjectSyncPreview { guard let service else { throw SkillboxError.commandFailed("Brak usługi") }; return try await service.previewProjectSync(projectID: project.id) }
    @discardableResult
    func syncEverything(_ project: Project, overwritingEdits: Bool = false) async -> Bool { await performing { _ = try await self.requireService().syncProjectTransaction(projectID: project.id, overwritingEdits: overwritingEdits); self.message = "Zsynchronizowano \(project.name)" } }
    /// `ids` narrows the preview to a group or a selection; `nil` means every project.
    func previewAllProjectsSync(ids: Set<UUID>? = nil) async throws -> [ProjectSyncPlan] { try await requireService().previewAllProjectsSync(projectIDs: ids) }
    /// `nil` when the run could not even start; an empty list is a run over no projects.
    func syncAllProjects(ids: Set<UUID>? = nil) async -> [ProjectSyncOutcome]? {
        isWorking = true
        defer { isWorking = false; progress = nil }
        do {
            guard let service else { throw SkillboxError.commandFailed("Brak usługi") }
            let outcomes = try await service.syncAllProjectsTransactions(projectIDs: ids, progress: progressHandler)
            let synced = outcomes.filter { $0.state == .synced }.count
            let upToDate = outcomes.filter { $0.state == .upToDate }.count
            if synced + upToDate == outcomes.count {
                message = upToDate == 0 ? (ids == nil ? "Zsynchronizowano wszystkie projekty: \(synced)" : "Zsynchronizowano projekty: \(synced)") : "Zsynchronizowano \(synced), bez zmian \(upToDate)"
                record(.success, message)
            }
            else {
                message = "Zsynchronizowano \(synced) z \(PolishNoun.projectGenitive(outcomes.count))"
                record(.error, message)
                for problem in Self.problems(in: outcomes) { record(.error, problem) }
            }
            await reload()
            return outcomes
        } catch {
            await reload()
            message = error.localizedDescription
            record(.error, message)
            return nil
        }
    }
    private static func problems(in outcomes: [ProjectSyncOutcome]) -> [String] {
        outcomes.compactMap { outcome in
            switch outcome.state {
            case .blocked(let reason), .failed(let reason): "\(outcome.plan.project.name): \(reason)"
            case .synced, .upToDate, .skipped: nil
            }
        }
    }
    /// Review exact updates before running the full workflow.
    func refresh() async { await prepareUpdateReview(synchronizing: true) }
    func projectConfiguration(_ project: Project) async throws -> ProjectConfigurationReport {
        guard let service else { throw SkillboxError.commandFailed("Brak usługi") }
        return try await service.projectConfiguration(projectID: project.id)
    }
    func syncGlobal() async -> Bool {
        isWorking = true; defer { isWorking = false }
        do {
            guard let service else { throw SkillboxError.commandFailed("Brak usługi") }
            try SkillboxService.requireUserDirectoriesWritable(libraryOverridden: opensOverriddenLibrary)
            let previews = try await service.syncGlobalSelection(home: userHome)
            message = "Zsynchronizowano Ten Mac: \(previews.count) narzędzi"
            record(.success, message); await loadGlobalState(); return true
        } catch { message = error.localizedDescription; record(.error, message); await loadGlobalState(); return false }
    }
    // The global selection is read into `global` by `reload()` and written through `saveSelection`,
    // like every other place — only the preview stays a call of its own, because it inspects the
    // user's skill directories rather than the library.
    func previewGlobalSync(_ selection: AttachmentSelection? = nil) async throws -> [SkillSyncPreview] { try await requireService().previewGlobalSync(selection: selection) }
    func previewGlobalDocs(_ selection: AttachmentSelection? = nil) async throws -> [GlobalDocPreview] { try await requireService().previewGlobalDocs(selection: selection) }
    func previewGlobalHooks(_ selection: AttachmentSelection? = nil) async throws -> [HookPreview] { try await requireService().previewGlobalHooks(selection: selection) }
    func analyzeMCP(_ text: String, singleServerName: String? = nil) async throws -> MCPImportSummary { guard let service else { throw SkillboxError.commandFailed("Brak usługi") }; return try await service.analyzeMCPJSON(text, singleServerName: singleServerName) }
    func importMCP(_ text: String, serverNames: Set<String>, singleServerName: String? = nil) async throws -> MCPImportSummary {
        guard let service else { throw SkillboxError.commandFailed("Brak usługi") }
        let result = try await service.importMCPJSON(text, serverNames: serverNames, singleServerName: singleServerName)
        await reload()
        message = "Zaimportowano \(PolishNoun.server(result.servers.count))"
        record(.success, message)
        return result
    }
    /// Applies every server the JSON describes — no selection step, because this text is a re-edit
    /// of the library's own configuration rather than something pasted in from elsewhere.
    func moveLibrary(to url: URL) async {
        isWorking = true; defer { isWorking = false }
        do {
            guard !opensOverriddenLibrary else { throw SkillboxError.invalidInput("Okno otwarto z SKILLBOX_HOME, więc wybrany folder i tak nie zostałby tu użyty — uruchom Agentbox bez tej zmiennej i spróbuj ponownie") }
            let switched = try await SkillboxService.switchLibrary(to: url, from: service)
            service = switched.service
            rootPath = url.standardizedFileURL.path
            serviceError = nil
            selection = nil
            drafts = [:]
            // The watch belongs to a folder, so switching libraries moves it.
            startWatchingLibrary()
            message = switched.attachedExisting ? "Podłączono istniejącą bibliotekę" : "Biblioteka skopiowana do nowego folderu"
            record(.success, message)
            await reload()
        }
        catch { reportError(error) }
    }
    /// The action's result is recorded before `reload()`: a reload that fails reports its own error,
    /// and must not turn that error into the text of the success entry.
    // MARK: Skill insights, upstream, MCP check, library Git

    /// The skill list's usage column. It reads the clients' session logs, which run to gigabytes, so
    /// it is read again at most every ten minutes and off the service actor; the other columns
    /// follow each reload.
    func loadSkillInsights(now: Date = .now) async {
        guard now.timeIntervalSince(usageLoadedAt) > 600 else { return }
        usageLoadedAt = now
        let ids = skills.map(\.id), home = userHome
        do { skillUsage = try await Task.detached { try SkillboxService.usageCounts(ids: ids, home: home) }.value }
        catch { reportError(error) }
    }

    /// A quiet check for skill updates every twelve hours, so the badge at `Biblioteka` is there
    /// without anyone remembering to click. It fetches nothing it would not fetch on a click and
    /// writes only the first record of a repository's skills.
    func checkUpdatesInBackgroundIfDue(now: Date = .now) async {
        let key = "AgentboxLastSkillUpdateCheck"
        guard let service, !isWorking, now.timeIntervalSince(UserDefaults.standard.object(forKey: key) as? Date ?? .distantPast) > 12 * 3600 else { return }
        UserDefaults.standard.set(now, forKey: key)
        do {
            let plan = try await service.previewSkillUpdates()
            updateAvailable = Set(plan.updates.map(\.id))
            upstreamPending = plan.newUpstream
            hasCheckedUpdates = true
            try await service.recordUpstream(plan.scans, markingNewAsSeen: false)
            if !plan.failed.isEmpty { record(.error, "Automatyczne sprawdzenie aktualizacji: " + plan.failed.map { "\($0.id): \($0.reason)" }.joined(separator: "; ")) }
        } catch { record(.error, "Automatyczne sprawdzenie aktualizacji: \(error.localizedDescription)") }
    }

    /// Imports one skill a source repository added — the same as `agentbox add <repo> --path <folder>`.
    @discardableResult
    func addUpstream(_ item: UpstreamSkill) async -> Bool {
        await performing {
            let result = try await self.requireService().addGitCollection(url: item.location, subpath: item.path == "." ? nil : item.path, branch: item.branch)
            self.upstreamPending.removeAll { $0 == item }
            self.message = "Dodano \(result.imported.map(\.id).joined(separator: ", "))" + (await self.auditNote(result.imported.map(\.id)))
        }
    }

    /// Static checks always; `live` also starts the servers and asks for their tools. Run in the
    /// environment of a login shell: a window opened from Finder has neither Homebrew's `PATH` nor
    /// the variables the clients see when started from a terminal.
    @discardableResult
    func checkMCPServers(live: Bool, acceptingTools: Bool = false) async -> Bool {
        await performing {
            let service = try self.requireService()
            let environment = try await Task.detached { try SkillboxService.loginShellEnvironment() }.value
            var results = try await service.checkMCP(environment: environment)
            if live { results = SkillboxService.merging(live: try await service.checkMCPLive(environment: environment, acceptingTools: acceptingTools), into: results) }
            self.mcpCheck = Dictionary(results.map { ($0.server, $0) }, uniquingKeysWith: { a, _ in a })
            let errors = results.filter(\.hasErrors).count, warnings = results.filter { !$0.hasErrors && !$0.problems.isEmpty }.count
            self.message = "Sprawdzono \(PolishNoun.server(results.count)): błędy w \(errors), ostrzeżenia w \(warnings)" + (acceptingTools ? "; przyjęto obecne narzędzia" : "")
        }
    }

    /// Like the MCP check, in a login shell's environment: hooks run from clients started in a
    /// terminal, with Homebrew's `PATH`, which a window opened from Finder does not have.
    @discardableResult
    func checkHooks() async -> Bool {
        await performing {
            let service = try self.requireService()
            let environment = try await Task.detached { try SkillboxService.loginShellEnvironment() }.value
            let results = try await service.checkHooks(environment: environment)
            self.hookCheck = Dictionary(results.map { ($0.hook, $0) }, uniquingKeysWith: { a, _ in a })
            let errors = results.filter(\.hasErrors).count, warnings = results.filter { !$0.hasErrors && !$0.problems.isEmpty }.count
            self.message = "Sprawdzono \(PolishNoun.hook(results.count)): błędy w \(errors), ostrzeżenia w \(warnings)"
        }
    }

    func loadGitStatus() async { do { gitStatus = try await service?.libraryGitStatus() } catch { reportError(error) } }
    @discardableResult
    func initGit(remote: String) async -> Bool {
        let created = await performing { try await self.requireService().initLibraryGit(remote: remote.isEmpty ? nil : remote); self.message = "Biblioteka jest repozytorium Git: skills/, catalog.json i docs.json" }
        await loadGitStatus(); return created
    }
    @discardableResult
    func pushGit(message text: String) async -> Bool {
        let pushed = await performing {
            let committed = try await self.requireService().pushLibraryGit(message: text.isEmpty ? nil : text)
            self.message = committed ? "Zapisano zmiany i wypchnięto bibliotekę" : "Brak nowych zmian; wypchnięto wcześniejsze commity"
        }
        await loadGitStatus(); return pushed
    }
    @discardableResult
    func pullGit() async -> Bool {
        let pulled = await performing { try await self.requireService().pullLibraryGit(); self.message = "Pobrano bibliotekę. Pliki w projektach zmieni synchronizacja." }
        await loadGitStatus(); return pulled
    }

    func loadMCPBackups() async { do { mcpBackups = try await service?.mcpBackups() ?? [] } catch { reportError(error) } }
    func restoreMCPBackup(_ backup: MCPBackup) async {
        await perform { let restored = try await self.requireService().restoreMCPBackup(backup.id); self.message = "Przywrócono \(restored.file). Następna synchronizacja zatrzyma się na tych wpisach; nadpiszesz je z --overwrite." }
        await loadMCPBackups()
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) async { isWorking = true; defer { isWorking = false }; do { try await action(); if !message.isEmpty { record(.success, message) }; await reload() } catch { await reload(); reportError(error) } }
    /// `perform` for an action a sheet stays open for. The result says whether it succeeded, so a
    /// form can show the reason next to the field that caused it instead of dismissing and leaving
    /// the message to the status bar.
    @discardableResult
    private func performing(_ action: @escaping @MainActor () async throws -> Void) async -> Bool {
        isWorking = true; defer { isWorking = false }
        do { try await action(); if !message.isEmpty { record(.success, message) }; await reload(); return true }
        catch { await reload(); reportError(error); return false }
    }
    private func record(_ kind: OperationLogEntry.Kind, _ text: String) {
        operationLog.insert(OperationLogEntry(kind: kind, text: text), at: 0)
        if operationLog.count > 100 { operationLog.removeLast(operationLog.count - 100) }
        guard let historyFile else { return }
        do { try historyFile.save(operationLog); historyWriteFailed = false }
        catch {
            // Shown in the window once, never written: writing it would fail the same way.
            guard !historyWriteFailed else { return }
            historyWriteFailed = true
            operationLog.insert(OperationLogEntry(kind: .error, text: "Historia operacji nie zostanie zachowana po zamknięciu: \(error.localizedDescription)"), at: 0)
        }
    }
    func reportError(_ error: Error) { message = error.localizedDescription; record(.error, message) }
    static func csv(_ text: String) -> [String] { text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } }
}
