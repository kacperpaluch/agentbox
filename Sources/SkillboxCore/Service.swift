import Foundation

public actor SkillboxService {
    public let store: SkillboxStore
    private let fm = FileManager.default

    public init(root: URL? = nil) throws { store = try SkillboxStore(root: root) }

    public static func isExistingLibrary(at url: URL) -> Bool {
        let fm = FileManager.default
        let names = ["catalog.json", "projects.local.json", "selections.json", "mcp.json", "mcp-secrets.json"]
        if names.contains(where: { fm.fileExists(atPath: url.appending(path: $0).path) }) { return true }
        var isDirectory: ObjCBool = false
        return fm.fileExists(atPath: url.appending(path: "skills").path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    public func validateLibrary() async throws {
        _ = try await store.catalog()
        _ = try await store.configuration()
        _ = try await store.mcpConfiguration()
        _ = try await store.docsConfiguration()
        _ = try await store.secrets()
    }

    public func listSkills() async throws -> [Skill] { try await store.catalog().skills.sorted { $0.name < $1.name } }
    /// Projects as synchronization sees them: one that follows a parent folder is returned with
    /// the folder's settings already applied. `storedProjects()` returns the raw records an editor
    /// must load, so saving a project never freezes inherited settings into it.
    public func listProjects() async throws -> [Project] { try await store.configuration().resolvedProjects.sorted { $0.name < $1.name } }
    /// Each project with *its own* attachments filled in — never the folder's. An editor loads this,
    /// so saving a project that follows a folder cannot freeze the inherited settings into it, while
    /// a project with its own settings round-trips through an edit unchanged.
    public func storedProjects() async throws -> [Project] {
        let config = try await store.configuration()
        return config.projects.map { project in
            var stored = project
            let selection = config.storedSelection(for: .project(project.id))
            stored.tools = selection.tools
            stored.skillIDs = selection.skillIDs
            stored.tags = selection.skillTags
            stored.excludedSkillIDs = selection.excludedSkillIDs.isEmpty ? nil : selection.excludedSkillIDs
            return stored
        }.sorted { $0.name < $1.name }
    }

    public func skillMarkdown(skillID: String) async throws -> String {
        guard try await store.catalog().skills.contains(where: { $0.id == skillID }) else { throw SkillboxError.skillNotFound(skillID) }
        let url = await store.skillsDirectory.appending(path: skillID).appending(path: "SKILL.md")
        return try String(contentsOf: url, encoding: .utf8)
    }

    @discardableResult
    public func addLocal(path: String, id suppliedID: String? = nil) async throws -> Skill {
        let source = URL(fileURLWithPath: path).standardizedFileURL
        var catalog = try await store.catalog()
        let skill = try plannedImport(from: source, source: SkillSource(kind: .local, location: source.path), suppliedID: suppliedID, into: &catalog)
        let saved = catalog
        try await replacingLibrarySkills([(source, skill.id)]) { try await self.store.save(saved) }
        return skill
    }

    public func addGitCollection(url: String, subpath: String? = nil, branch: String? = nil, id: String? = nil) async throws -> GitImportResult {
        let input = Self.normalizeGitInput(url: url, subpath: subpath, branch: branch)
        guard Self.isAllowedGitLocation(input.url) else { throw SkillboxError.invalidSkill("dozwolone źródła Git: https, http, ssh, git, file lub składnia user@host:path") }
        let temp = fm.temporaryDirectory.appending(path: "skillbox-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: temp) }
        var args = ["clone", "--depth", "1"]
        if let branch = input.branch { args += ["--branch", branch] }
        args += ["--", input.url, temp.path]
        _ = try ProcessRunner.run("/usr/bin/git", args)
        let revision = try ProcessRunner.run("/usr/bin/git", ["rev-parse", "HEAD"], cwd: temp)
        let base = input.subpath.map { temp.appending(path: $0) } ?? temp
        let candidates = discoverSkills(in: base)
        guard !candidates.isEmpty else { throw SkillboxError.invalidSkill("brak SKILL.md w \(input.subpath ?? "repozytorium")") }
        if id != nil, candidates.count > 1 { throw SkillboxError.invalidSkill("--id można podać tylko dla pojedynczego skilla") }
        // The whole import is one catalog read and one save: a save per candidate burned one of
        // the ten recovery snapshots each, and an error mid-loop left a partially saved catalog.
        var catalog = try await store.catalog()
        var imported: [Skill] = []
        var skipped: [SkippedSkill] = []
        var copies: [(source: URL, id: String)] = []
        for candidate in candidates {
            let tempPath = temp.resolvingSymlinksInPath().path
            let candidatePath = candidate.resolvingSymlinksInPath().path
            let relative: String?
            if candidatePath == tempPath { relative = nil }
            else if candidatePath.hasPrefix(tempPath + "/") { relative = String(candidatePath.dropFirst(tempPath.count + 1)) }
            else { throw SkillboxError.unsafePath(candidatePath) }
            let source = SkillSource(kind: .git, location: input.url, subpath: relative, branch: input.branch, revision: revision)
            let skillID = id ?? Self.defaultSkillID(relative: relative, candidate: candidate, repository: input.url)
            // One candidate conflicting with an unrelated existing skill (or being otherwise
            // invalid) is recorded and skipped rather than aborting the batch — a repository with
            // 25 skills should not fail to import 24 of them because one id collides.
            do {
                // Two candidates resolving to one id would install one over the other.
                guard !copies.contains(where: { $0.id == skillID }) else { throw SkillboxError.duplicateSkill(skillID) }
                // A skill that cannot be installed as a tree (a link leading outside it) is skipped
                // here with its reason, instead of failing the whole batch at install time.
                _ = try SkillTree.read(candidate)
                if let index = catalog.skills.firstIndex(where: { $0.id == skillID }) {
                    guard catalog.skills[index].source.kind == .git, Self.sameGitLocation(catalog.skills[index].source.location, input.url) else { throw SkillboxError.duplicateSkill(skillID) }
                    guard fm.fileExists(atPath: candidate.appending(path: "SKILL.md").path) else { throw SkillboxError.invalidSkill("brak SKILL.md w \(candidate.path)") }
                    catalog.skills[index].source = source
                    catalog.skills[index].updatedAt = .now
                    imported.append(catalog.skills[index])
                } else {
                    imported.append(try plannedImport(from: candidate, source: source, suppliedID: skillID, into: &catalog))
                }
                copies.append((candidate, skillID))
            } catch { skipped.append(SkippedSkill(id: skillID, reason: error.localizedDescription)) }
        }
        guard !imported.isEmpty else { throw SkillboxError.invalidSkill(skipped.first?.reason ?? "nie zaimportowano żadnego skilla") }
        let saved = catalog
        try await replacingLibrarySkills(copies) { try await self.store.save(saved) }
        return GitImportResult(imported: imported, skipped: skipped)
    }

    private func discoverSkills(in root: URL) -> [URL] {
        if fm.fileExists(atPath: root.appending(path: "SKILL.md").path) { return [root] }
        return (fm.enumerator(at: root, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? [])
            .filter { $0.lastPathComponent == "SKILL.md" }.map { $0.deletingLastPathComponent() }
            .sorted { $0.path < $1.path }
    }

    /// Adds one skill to the passed-in catalog without saving it, so a batch import can make
    /// one save (and one recovery snapshot) for any number of skills.
    /// Validates one new skill and adds it to `catalog`. The directory is copied by the caller,
    /// together with the rest of its batch, in `replacingLibrarySkills`.
    private func plannedImport(from sourceURL: URL, source: SkillSource, suppliedID: String?, into catalog: inout Catalog) throws -> Skill {
        guard fm.fileExists(atPath: sourceURL.appending(path: "SKILL.md").path) else { throw SkillboxError.invalidSkill("brak SKILL.md w \(sourceURL.path)") }
        // With no identifier given, the `name` the skill declares for itself wins over the folder it
        // happens to sit in: a skill kept as `mealie/SKILL/SKILL.md` used to arrive as "skill".
        let folder = sourceURL.lastPathComponent
        let declared = suppliedID == nil ? try Self.declaredName(in: sourceURL.appending(path: "SKILL.md")) : nil
        let candidates = (suppliedID.map { [$0] } ?? [declared, folder].compactMap { $0?.lowercased().replacingOccurrences(of: " ", with: "-") })
        guard let id = candidates.first(where: { $0.range(of: "^[a-z0-9]+(?:-[a-z0-9]+)*$", options: .regularExpression) != nil }) else { throw SkillboxError.invalidSkill(candidates.last ?? folder) }
        guard !catalog.skills.contains(where: { $0.id == id }) else { throw SkillboxError.duplicateSkill(id) }
        let skill = Skill(id: id, name: id, source: source)
        catalog.skills.append(skill)
        return skill
    }

    /// The `name` from a `SKILL.md` front matter block, or nil when the file declares none.
    /// A file that cannot be read is an error, not a skill without a name.
    static func declaredName(in file: URL) throws -> String? {
        let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") else { return nil }
        guard let line = lines[1..<end].first(where: { $0.hasPrefix("name:") }) else { return nil }
        let value = line.dropFirst(5).trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
        return value.isEmpty ? nil : value
    }

    /// Test hook: called with `install:<id>` before each library directory is replaced and with
    /// `commit` before the metadata is saved, so a test can fail the second step of a batch.
    nonisolated(unsafe) static var injectedFailure: ((String) throws -> Void)?

    /// Replaces whole library skill directories, then runs `commit` — the catalog save that makes
    /// them official — as one operation.
    ///
    /// The shape `applySkillUpdates` already had: every new tree is copied aside before the first
    /// original moves, originals are kept until `commit` succeeded, and any failure — a later copy,
    /// or the save itself — puts every directory back. Import, reimport and adoption used to replace
    /// directories one by one and drop each previous copy straight away, so a failure on the second
    /// skill left the first one overwritten with no way back.
    func replacingLibrarySkills(_ items: [(source: URL, id: String)], commit: () async throws -> Void) async throws {
        guard !items.isEmpty else { try await commit(); return }
        guard Set(items.map(\.id)).count == items.count else { throw SkillboxError.invalidSkill("powtórzony skill w jednej operacji") }
        let library = await store.skillsDirectory
        let scratch = Self.scratchDirectory()
        try fm.createDirectory(at: scratch.appending(path: "new"), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try fm.createDirectory(at: scratch.appending(path: "old"), withIntermediateDirectories: true)
        var keep = false
        defer { if !keep { try? fm.removeItem(at: scratch) } }
        for (index, item) in items.enumerated() {
            guard Self.isSafeSkillID(item.id) else { throw SkillboxError.unsafePath(item.id) }
            guard fm.fileExists(atPath: item.source.path) else { throw SkillboxError.invalidSkill(item.source.path) }
            // Read as a skill tree rather than copied as a file-system item. `copyItem` took a
            // repository's `.git` along with a skill at its root — which then reached every project
            // as an embedded repository — and turned a symlinked folder into a symlink in the
            // library instead of a copy of what it points at. `SkillTree` is what updates already
            // use: no `.git`, and no link that leads outside the skill.
            try SkillTree.read(item.source.resolvingSymlinksInPath()).write(to: scratch.appending(path: "new/\(index)"))
        }
        try fm.createDirectory(at: library, withIntermediateDirectories: true)
        var moved: [(target: URL, saved: URL?)] = []
        do {
            for (index, item) in items.enumerated() {
                try Self.injectedFailure?("install:\(item.id)")
                let target = library.appending(path: item.id)
                var saved: URL?
                if fm.fileExists(atPath: target.path) {
                    saved = scratch.appending(path: "old/\(index)")
                    try fm.moveItem(at: target, to: saved!)
                }
                moved.append((target, saved))
                try fm.moveItem(at: scratch.appending(path: "new/\(index)"), to: target)
            }
            try Self.injectedFailure?("commit")
            try await commit()
        } catch {
            var report = RollbackReport()
            for item in moved.reversed() {
                report.attempt(item.target.lastPathComponent) {
                    if fm.fileExists(atPath: item.target.path) { try fm.removeItem(at: item.target) }
                    if let saved = item.saved { try fm.moveItem(at: saved, to: item.target) }
                }
            }
            keep = !report.succeeded
            throw report.error(after: error, keeping: keep ? scratch.path : nil)
        }
    }

    /// Puts the moved skill directories back and returns the error to report.
    ///
    /// The same rule the synchronization rollback follows: a restore that fails is reported next to
    /// the error that caused it, and the copy it was restoring from is kept rather than deleted on
    /// the way out. This path had the old shape — `try?` around the move, then `try?` around the
    /// removal — which is how a failed deletion could take the skills with it and say nothing.
    static func restoring(_ moved: [(from: URL, to: URL)], after error: Error, scratch: URL) -> Error {
        let fm = FileManager.default
        var report = RollbackReport()
        for item in moved.reversed() {
            report.attempt(item.from.lastPathComponent) {
                // Something standing where the skill used to be means the restore cannot be
                // completed either — and that is exactly when the copy has to be kept.
                guard !fm.fileExists(atPath: item.from.path) else {
                    throw SkillboxError.unsafePath("w tym miejscu znajduje się już coś innego")
                }
                try fm.moveItem(at: item.to, to: item.from)
            }
        }
        if report.succeeded { try? fm.removeItem(at: scratch) }
        return report.error(after: error, keeping: report.succeeded ? nil : scratch.path)
    }

    /// The library directory of a skill, guaranteed to sit directly inside `skills/`.
    ///
    /// The identifier is checked instead of the resulting path. Standardizing the two URLs and
    /// comparing them looks equivalent but is not: `standardizedFileURL` resolves `/private/tmp` to
    /// `/tmp` and marks an existing directory with a trailing slash, and it does so on one side of
    /// the comparison only — which rejected perfectly valid libraries depending on where they live.
    func skillDirectory(_ skillID: String) async throws -> URL {
        guard !skillID.isEmpty, !skillID.contains("/"), skillID != ".", skillID != ".." else {
            throw SkillboxError.unsafePath(skillID)
        }
        return await store.skillsDirectory.appending(path: skillID)
    }

    /// Creates a skill from text written or pasted in the app, with no folder on disk to import
    /// from. The library copy is the original, so the source is local and points at the library
    /// itself — exactly what `saveSkillMarkdown` needs to keep the skill editable afterwards.
    @discardableResult
    public func createSkill(id: String, name: String = "", description: String = "", content: String, tags: [String] = [], attachments: [URL] = []) async throws -> Skill {
        let id = id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().replacingOccurrences(of: " ", with: "-")
        guard id.range(of: "^[a-z0-9]+(?:-[a-z0-9]+)*$", options: .regularExpression) != nil else {
            throw SkillboxError.invalidSkill("identyfikator może zawierać tylko małe litery, cyfry i pojedyncze myślniki: \(id)")
        }
        var catalog = try await store.catalog()
        guard !catalog.skills.contains(where: { $0.id == id }) else { throw SkillboxError.duplicateSkill(id) }
        let displayName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? id : name.trimmingCharacters(in: .whitespacesAndNewlines)
        let document = Self.skillDocument(name: displayName, description: description, body: content)
        let directory = try await skillDirectory(id)
        guard !fm.fileExists(atPath: directory.path) else { throw SkillboxError.duplicateSkill(id) }
        let skill = Skill(id: id, name: displayName, tags: Self.normalizedTags(tags), source: SkillSource(kind: .local, location: directory.path))
        catalog.skills.append(skill)
        // Built aside and moved in together with the catalog save: a script that cannot be copied
        // or a failed save leaves no directory behind to block the next attempt with the same id.
        let stage = Self.scratchDirectory()
        defer { try? fm.removeItem(at: stage) }
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        try document.write(to: stage.appending(path: "SKILL.md"), atomically: true, encoding: .utf8)
        try attach(attachments, to: stage, replacing: false)
        let updated = catalog
        try await replacingLibrarySkills([(stage, id)]) { try await store.save(updated) }
        return skill
    }

    /// Copies files and folders the user picked — scripts, templates, reference documents — into a
    /// skill directory being prepared in `stage`. A folder arrives under its own name with
    /// everything inside it, a file lands next to `SKILL.md`. Nothing in the library is touched
    /// here; `replacingLibrarySkills` reads the stage as a skill tree afterwards, which is what
    /// refuses a link leading outside the skill.
    private func attach(_ files: [URL], to stage: URL, replacing: Bool) throws {
        // Lowercased, because the default macOS volume would let `Run.sh` overwrite `run.sh`.
        let names = files.map { $0.lastPathComponent.lowercased() }
        guard Set(names).count == names.count else { throw SkillboxError.invalidSkill("dwa dodawane pliki mają tę samą nazwę") }
        for file in files {
            let name = file.lastPathComponent
            guard name.lowercased() != "skill.md" else { throw SkillboxError.invalidSkill("SKILL.md nie jest plikiem dodatkowym — jego treść edytuje się osobno") }
            // The skill tree drops these without a word; a file the user chose is refused instead.
            guard name != ".git", name != ".DS_Store" else { throw SkillboxError.invalidSkill("\(name) nie jest zasobem skilla") }
            let source = file.resolvingSymlinksInPath()
            guard fm.fileExists(atPath: source.path) else { throw SkillboxError.invalidSkill("brak pliku \(file.path)") }
            let target = stage.appending(path: name)
            if fm.fileExists(atPath: target.path) {
                guard replacing else { throw SkillboxError.invalidSkill("skill ma już \(name)") }
                try fm.removeItem(at: target)
            }
            try fm.copyItem(at: source, to: target)
        }
    }

    /// Adds scripts and other resources to a skill that lives in the library, and bumps
    /// `updatedAt` so projects holding the skill report as outdated.
    ///
    /// Local skills only, for the reason `saveSkillMarkdown` gives: a Git update replaces the whole
    /// directory. An existing name is refused unless `replacing` — the caller asks the user first.
    public func addSkillFiles(skillID: String, files: [URL], replacing: Bool = false) async throws {
        var catalog = try await store.catalog()
        guard let index = catalog.skills.firstIndex(where: { $0.id == skillID }) else { throw SkillboxError.skillNotFound(skillID) }
        guard catalog.skills[index].source.kind == .local else {
            throw SkillboxError.invalidSkill("skille z Git są zastępowane przy aktualizacji, więc nie można dodawać do nich plików")
        }
        guard Self.isSafeSkillID(skillID) else { throw SkillboxError.unsafePath(skillID) }
        guard !files.isEmpty else { return }
        let stage = Self.scratchDirectory()
        defer { try? fm.removeItem(at: stage) }
        try SkillTree.read(try await skillDirectory(skillID)).write(to: stage)
        try attach(files, to: stage, replacing: replacing)
        catalog.skills[index].updatedAt = .now
        let updated = catalog
        try await replacingLibrarySkills([(stage, skillID)]) { try await store.save(updated) }
    }

    /// Everything a skill carries besides `SKILL.md`, so the app can show that a skill comes with
    /// scripts before an agent is allowed to run them.
    public func skillFiles(skillID: String) async throws -> [SkillFile] {
        guard try await store.catalog().skills.contains(where: { $0.id == skillID }) else { throw SkillboxError.skillNotFound(skillID) }
        guard Self.isSafeSkillID(skillID) else { throw SkillboxError.unsafePath(skillID) }
        return try SkillTree.read(try await skillDirectory(skillID)).entries
            .filter { $0.value.kind != .directory && $0.key != "SKILL.md" }
            .map { SkillFile(path: $0.key, size: $0.value.data.count, isExecutable: $0.value.permissions & 0o111 != 0) }
            .sorted { $0.path < $1.path }
    }

    /// Wraps written text in the YAML front matter a `SKILL.md` needs. Content that already starts
    /// with a `---` block is a complete file the user pasted, and is left exactly as it is.
    static func skillDocument(name: String, description: String, body: String) -> String {
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("---") { return text + "\n" }
        var header = "---\nname: \(yamlScalar(name))\n"
        let description = description.trimmingCharacters(in: .whitespacesAndNewlines)
        if !description.isEmpty { header += "description: \(yamlScalar(description))\n" }
        header += "---\n\n"
        return header + text + "\n"
    }

    /// Quotes a value whose punctuation would otherwise change the meaning of the YAML line.
    static func yamlScalar(_ value: String) -> String {
        let plain = value.range(of: "^[A-Za-z0-9][A-Za-z0-9 ._/()-]*$", options: .regularExpression) != nil
        guard !plain else { return value }
        return "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// Saves edited `SKILL.md` content back into the library copy and bumps `updatedAt`, so every
    /// project that already has this skill immediately reports as outdated.
    ///
    /// Only local skills are editable. A Git-backed skill is replaced wholesale by `update`, so an
    /// in-app edit would be silently thrown away the next time the user pulls a new revision.
    public func saveSkillMarkdown(skillID: String, content: String) async throws {
        var catalog = try await store.catalog()
        guard let index = catalog.skills.firstIndex(where: { $0.id == skillID }) else { throw SkillboxError.skillNotFound(skillID) }
        guard catalog.skills[index].source.kind == .local else {
            throw SkillboxError.invalidSkill("skille z Git są zastępowane przy aktualizacji, więc nie można ich edytować w aplikacji")
        }
        let directory = try await skillDirectory(skillID)
        let file = directory.appending(path: "SKILL.md")
        // Without `updatedAt` saved, projects never learn about the edit, so a failed catalog save
        // takes the file back with it.
        let previous = fm.fileExists(atPath: file.path) ? try Data(contentsOf: file) : nil
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        try content.write(to: file, atomically: true, encoding: .utf8)
        catalog.skills[index].updatedAt = .now
        do { try await store.save(catalog) } catch {
            var report = RollbackReport()
            report.attempt(file.path) {
                if let previous { try previous.write(to: file, options: .atomic) } else { try fm.removeItem(at: file) }
            }
            throw report.error(after: error)
        }
    }

    public func setTags(skillID: String, tags: [String]) async throws {
        var catalog = try await store.catalog()
        guard let index = catalog.skills.firstIndex(where: { $0.id == skillID }) else { throw SkillboxError.skillNotFound(skillID) }
        catalog.skills[index].tags = Self.normalizedTags(tags)
        try await store.save(catalog)
    }

    public func addTags(skillIDs: [String], tags: [String]) async throws {
        var catalog = try await store.catalog()
        let normalized = tags.map { $0.lowercased() }.filter { !$0.isEmpty }
        var found = Set<String>()
        for index in catalog.skills.indices where skillIDs.contains(catalog.skills[index].id) {
            catalog.skills[index].tags = Array(Set(catalog.skills[index].tags + normalized)).sorted()
            found.insert(catalog.skills[index].id)
        }
        if let missing = skillIDs.first(where: { !found.contains($0) }) { throw SkillboxError.skillNotFound(missing) }
        try await store.save(catalog)
    }

    public func deleteSkill(skillID: String) async throws {
        try await deleteSkills(skillIDs: [skillID])
    }

    /// Removes a selection of library skills as one user action. All IDs are validated before
    /// changing either the catalog or project assignments, so a stale selection cannot result in
    /// a partial deletion.
    public func deleteSkills(skillIDs: [String]) async throws {
        let ids = Set(skillIDs)
        guard !ids.isEmpty else { return }
        var catalog = try await store.catalog()
        if let missing = ids.first(where: { id in !catalog.skills.contains(where: { $0.id == id }) }) {
            throw SkillboxError.skillNotFound(missing)
        }
        var directories: [URL] = []
        for id in ids { directories.append(try await skillDirectory(id)) }
        catalog.skills.removeAll { ids.contains($0.id) }
        // One pass over every place — projects, parent folders and this Mac alike. Before selections
        // lived in one map this needed two loops that had to be kept in step.
        //
        // Read *before* anything is removed: this file can fail to decode, and deleting the
        // directories first meant a failure here left the skills gone from disk while the catalog
        // still listed them — a library nothing could repair.
        var projects = try await store.configuration()
        for key in projects.selections.keys {
            projects.selections[key]?.skillIDs.removeAll { ids.contains($0) }
            projects.selections[key]?.excludedSkillIDs.removeAll { ids.contains($0) }
        }
        // The directories move aside first and are dropped only once the metadata write succeeded,
        // so a failed save puts the library back exactly as it was.
        let scratch = Self.scratchDirectory()
        try fm.createDirectory(at: scratch, withIntermediateDirectories: true)
        var moved: [(from: URL, to: URL)] = []
        do {
            for directory in directories where fm.fileExists(atPath: directory.path) {
                let aside = scratch.appending(path: directory.lastPathComponent)
                try fm.moveItem(at: directory, to: aside)
                moved.append((directory, aside))
            }
            try await store.save(catalog, projects)
        } catch {
            throw Self.restoring(moved, after: error, scratch: scratch)
        }
        try? fm.removeItem(at: scratch)
    }

    @discardableResult
    public func addProject(name: String, path: String, tools: [Tool]) async throws -> Project {
        let url = URL(fileURLWithPath: path).standardizedFileURL
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else { throw SkillboxError.projectNotFound(path) }
        var config = try await store.configuration()
        guard !config.projects.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else { throw SkillboxError.invalidInput("projekt o nazwie \(name) już istnieje") }
        try Self.assertFolderFree(url.path, in: config)
        let project = Project(name: name, path: url.path)
        config.projects.append(project)
        config.selections[project.id.uuidString] = AttachmentSelection(tools: tools)
        // The same starting point the full `addProject` gives, so a project added from the CLI is
        // not quietly the one that keeps letting a globally-disabled server back in.
        var mcp = try await store.mcpConfiguration()
        Self.applyDefaultDisabledGlobalServers(&mcp, selectionID: project.id)
        try await store.save(config, mcp)
        // Returned with its tools filled in, like `storedProjects()` does: the caller holds a usable
        // record rather than one whose attachments look empty because they live elsewhere now.
        var returned = project
        returned.tools = tools
        return returned
    }

    /// Creates a project and its skill, MCP and document assignments in one operation. The GUI used
    /// to call separate methods for each, which took a snapshot per call for a single user action.
    @discardableResult
    public func addProject(_ project: Project, selection: AttachmentSelection) async throws -> Project {
        let url = URL(fileURLWithPath: project.path).standardizedFileURL
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else { throw SkillboxError.projectNotFound(project.path) }
        var config = try await store.configuration()
        guard !config.projects.contains(where: { $0.name.caseInsensitiveCompare(project.name) == .orderedSame }) else { throw SkillboxError.invalidInput("projekt o nazwie \(project.name) już istnieje") }
        try Self.assertFolderFree(url.path, in: config)
        var stored = project; stored.path = url.path
        config.projects.append(stored)
        var mcp = try await store.mcpConfiguration()
        // A standalone project owns its selection, so it is where the global-server defaults land.
        Self.applyDefaultDisabledGlobalServers(&mcp, selectionID: stored.id)
        config.selections[stored.id.uuidString] = Self.pruned(selection, catalog: try await store.catalog(), mcp: mcp, docs: try await store.docsConfiguration())
        try await store.save(config, mcp)
        return stored
    }

    public func updateProject(_ project: Project, selection: AttachmentSelection) async throws {
        var config = try await store.configuration()
        guard let index = config.projects.firstIndex(where: { $0.id == project.id }) else { throw SkillboxError.projectNotFound(project.name) }
        guard !config.projects.contains(where: { $0.id != project.id && $0.name.caseInsensitiveCompare(project.name) == .orderedSame }) else { throw SkillboxError.invalidInput("projekt o nazwie \(project.name) już istnieje") }
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: project.path, isDirectory: &isDirectory), isDirectory.boolValue else { throw SkillboxError.projectNotFound(project.path) }
        // Pointing a project at another folder used to leave everything Agentbox had written in the
        // old one, with nothing left that knew about it. The old folder is cleaned up through its
        // manifests first — the same `unsyncProject` a removal uses. A folder that was moved no
        // longer exists at the old path, and its files travelled with it to the new one.
        let previousPath = config.projects[index].path
        // Only a move is checked, so a library that already holds two projects in one folder can
        // still be edited — and taken apart.
        if URL(fileURLWithPath: previousPath).standardizedFileURL.path != URL(fileURLWithPath: project.path).standardizedFileURL.path {
            try Self.assertFolderFree(project.path, in: config, besides: project.id)
        }
        config.projects[index] = project
        // A project following its parent folder reads the folder's selection, so writing one under
        // its own id would only leave a record nothing ever uses.
        if config.inheritsRoot(config.projects[index]) {
            config.selections.removeValue(forKey: project.id.uuidString)
        } else {
            config.selections[project.id.uuidString] = Self.pruned(selection, catalog: try await store.catalog(), mcp: try await store.mcpConfiguration(), docs: try await store.docsConfiguration())
        }
        // Everything the save needs is read above. The old folder is cleaned and the new record
        // saved as one transaction: a failed save puts the old folder's files back, so the record
        // and the disk never disagree about where the project's files are.
        if URL(fileURLWithPath: previousPath).standardizedFileURL.path != URL(fileURLWithPath: project.path).standardizedFileURL.path,
           fm.fileExists(atPath: previousPath, isDirectory: &isDirectory), isDirectory.boolValue {
            let updated = config
            _ = try await unsyncProject(id: project.id, commit: { try await self.store.save(updated) })
        } else {
            try await store.save(config)
        }
    }

    /// Two projects in one folder share its manifests, so each synchronization would remove what
    /// the other one wrote.
    static func assertFolderFree(_ path: String, in config: LocalConfiguration, besides id: UUID? = nil) throws {
        let folder = URL(fileURLWithPath: path).standardizedFileURL.path
        guard let taken = config.projects.first(where: { $0.id != id && URL(fileURLWithPath: $0.path).standardizedFileURL.path == folder }) else { return }
        throw SkillboxError.invalidInput("folder \(folder) jest już dodany jako projekt \(taken.name)")
    }

    static func prunedServerIDs(_ serverIDs: [UUID], tags: [String], servers: [MCPServer]) -> [UUID] {
        let tagsByID = Dictionary(servers.map { ($0.id, $0.tags ?? []) }, uniquingKeysWith: { first, _ in first })
        return pruneRedundant(serverIDs, coveredBy: tags) { tagsByID[$0] ?? [] }
    }

    public func configureProject(name: String, skillIDs: [String], tags: [String]) async throws {
        var config = try await store.configuration()
        guard let index = config.projects.firstIndex(where: { $0.name == name }) else { throw SkillboxError.projectNotFound(name) }
        try Self.assertOwnSettings(config.projects[index], in: config)
        try await setSkillSelection(&config, id: config.projects[index].id, skillIDs: skillIDs, tags: tags)
        try await store.save(config)
    }

    /// Replaces only the skill half of a place's selection, leaving its servers, document and tools
    /// alone — what `agentbox project set --skills/--tags` means.
    private func setSkillSelection(_ config: inout LocalConfiguration, id: UUID, skillIDs: [String], tags: [String]) async throws {
        let catalog = try await store.catalog()
        try Self.requireKnown(skillIDs, among: catalog.skills.map(\.id), kind: "skille")
        var selection = config.storedSelection(for: .project(id))
        selection.skillIDs = skillIDs
        selection.skillTags = tags
        config.selections[id.uuidString] = Self.pruned(selection, catalog: catalog, mcp: try await store.mcpConfiguration(), docs: try await store.docsConfiguration())
    }

    /// Configuring a project that follows its parent folder would write a selection synchronization
    /// never reads. Saying so is more useful than a silent no-op.
    static func assertOwnSettings(_ project: Project, in config: LocalConfiguration) throws {
        guard config.inheritsRoot(project) else { return }
        throw SkillboxError.invalidInput("projekt \(project.name) korzysta z ustawień folderu nadrzędnego — zmień ustawienia folderu albo nadaj projektowi własne")
    }

    /// A tag owns everything it pulls in, so keeping an individual id for a tagged skill or server
    /// is a second source of truth: the editor already shows such an item as selected-by-tag, and
    /// the leftover id would silently keep it in the project after the tag is removed.
    static func pruneRedundant<ID: Hashable>(_ ids: [ID], coveredBy tags: [String], tagsOf: (ID) -> [String]) -> [ID] {
        let wanted = Set(normalizedTags(tags))
        return ids.filter { wanted.isDisjoint(with: tagsOf($0).map { $0.lowercased() }) }
    }

    /// Normalizes a project before it is stored: lowercased tags, no skill id that a selected tag
    /// already covers, and no skill id that the project excludes anyway.
    static func normalizedTags(_ tags: [String]) -> [String] {
        Array(Set(tags.map { $0.lowercased() }.filter { !$0.isEmpty })).sorted()
    }

    public func deleteProject(id: UUID) async throws { try await deleteProjects(ids: [id]) }

    /// Several projects in one save, so a selection removed together is one recovery snapshot. Every
    /// id is checked before anything changes.
    public func deleteProjects(ids: [UUID]) async throws {
        var config = try await store.configuration()
        var roots = config.roots
        for id in ids {
            guard let removed = config.projects.first(where: { $0.id == id }) else { throw SkillboxError.projectNotFound(id.uuidString) }
            // Removing a project from a watched parent folder is an answer, not an accident: without
            // this the folder would offer the very same subfolder again at the next scan.
            if let rootID = removed.rootID, let index = roots.firstIndex(where: { $0.id == rootID }) {
                roots[index].ignoredPaths = Self.standardized(roots[index].ignoredPaths + [removed.path]).sorted()
            }
        }
        let removing = Set(ids)
        config.projects.removeAll { removing.contains($0.id) }
        if roots != config.roots { config.projectRoots = roots }
        for id in removing { config.selections.removeValue(forKey: id.uuidString) }
        try await store.save(config)
    }

    /// Switches projects with their own settings back to their parent folder's, in one save. Their
    /// own selection is dropped, as the project editor does: a follower reads the folder's, and a
    /// leftover record would be a second source of truth nothing uses. A project without a parent
    /// folder refuses the whole operation.
    public func followRoot(projectIDs: [UUID]) async throws {
        var config = try await store.configuration()
        for id in projectIDs {
            guard let project = config.projects.first(where: { $0.id == id }) else { throw SkillboxError.projectNotFound(id.uuidString) }
            guard let rootID = project.rootID, config.roots.contains(where: { $0.id == rootID }) else {
                throw SkillboxError.invalidInput("projekt \(project.name) nie należy do folderu nadrzędnego")
            }
        }
        let ids = Set(projectIDs)
        for index in config.projects.indices where ids.contains(config.projects[index].id) {
            config.projects[index].overridesRoot = nil
            config.projects[index].manageGitignore = nil
            config.selections.removeValue(forKey: config.projects[index].id.uuidString)
        }
        try await store.save(config)
    }

    /// The opposite of `followRoot`: a project in a parent folder gets settings of its own, starting
    /// from exactly what it inherits today — the folder's selection, `.gitignore` choice and global
    /// MCP opt-outs — so nothing changes in its files until the user edits it. One save, so a failure
    /// leaves the project following its folder as before. A project already on its own settings is
    /// left alone; one outside a parent folder refuses.
    public func useOwnSettings(projectID: UUID) async throws {
        var config = try await store.configuration()
        guard let index = config.projects.firstIndex(where: { $0.id == projectID }) else { throw SkillboxError.projectNotFound(projectID.uuidString) }
        let project = config.projects[index]
        guard let root = config.root(for: project) else { throw SkillboxError.invalidInput("projekt \(project.name) nie należy do folderu nadrzędnego") }
        guard config.inheritsRoot(project) else { return }
        var mcp = try await store.mcpConfiguration()
        config.projects[index].overridesRoot = true
        config.projects[index].manageGitignore = root.manageGitignore
        config.selections[project.id.uuidString] = config.storedSelection(for: .root(root.id))
        var optOuts = mcp.projectDisabledGlobalServers ?? [:]
        optOuts[project.id.uuidString] = optOuts[root.id.uuidString]
        mcp.projectDisabledGlobalServers = optOuts.isEmpty ? nil : optOuts
        try await store.save(config, mcp)
    }

    /// Forgets every project whose folder is gone from disk, in one save. Existence is checked here,
    /// not taken from an earlier status, so a folder that came back in the meantime stays. Unlike
    /// `deleteProject` the path is not added to the parent's ignored list: there is nothing left to
    /// re-offer, and a folder recreated under the same name should be offered again.
    /// The one definition of "Brak folderu", shared by status, the CLI listing and deletion.
    public static func projectFolderExists(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    /// Projects whose folder is gone, in the order `listProjects` returns them.
    public func projectsWithoutFolder() async throws -> [Project] {
        try await listProjects().filter { !Self.projectFolderExists($0.path) }
    }

    @discardableResult
    public func deleteMissingProjects() async throws -> [Project] {
        var config = try await store.configuration()
        let missing = config.projects.filter { !Self.projectFolderExists($0.path) }
        guard !missing.isEmpty else { return [] }
        let ids = Set(missing.map(\.id))
        config.projects.removeAll { ids.contains($0.id) }
        for id in ids { config.selections.removeValue(forKey: id.uuidString) }
        try await store.save(config)
        return missing
    }

    /// Skill directories sitting in a project that Agentbox does not manage and that the library
    /// does not have yet. These are exactly the directories that block synchronization, so adopting
    /// one turns a conflict into a shared skill instead of forcing the user to delete their work.
    public func adoptableSkills(projectID: UUID) async throws -> [AdoptableSkill] {
        let config = try await store.configuration()
        guard let project = config.resolvedProjects.first(where: { $0.id == projectID }) else { throw SkillboxError.projectNotFound(projectID.uuidString) }
        let known = Set(try await store.catalog().skills.map(\.id))
        var found: [AdoptableSkill] = []
        for tool in project.tools {
            let target = URL(fileURLWithPath: project.path).appending(path: tool.projectSkillsPath)
            let managed = try Self.managedSkillIDs(at: target)
            let entries = fm.fileExists(atPath: target.path) ? try fm.contentsOfDirectory(at: target, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) : []
            for entry in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let id = entry.lastPathComponent
                guard !managed.contains(id), !known.contains(id) else { continue }
                guard fm.fileExists(atPath: entry.appending(path: "SKILL.md").path) else { continue }
                found.append(AdoptableSkill(suggestedID: id, path: entry.path, tool: tool))
            }
        }
        // The same skill can sit in .claude/skills and .codex/skills; adopt it once.
        var unique: [AdoptableSkill] = []
        for item in found where !unique.contains(where: { $0.suggestedID == item.suggestedID }) { unique.append(item) }
        return unique
    }

    @discardableResult
    public func adoptSkills(_ items: [AdoptableSkill]) async throws -> [Skill] {
        var catalog = try await store.catalog()
        var adopted: [Skill] = []
        var copies: [(source: URL, id: String)] = []
        for item in items {
            let source = URL(fileURLWithPath: item.path).standardizedFileURL
            let skill = try plannedImport(from: source, source: SkillSource(kind: .local, location: source.path), suppliedID: item.suggestedID, into: &catalog)
            adopted.append(skill)
            copies.append((source, skill.id))
        }
        let saved = catalog
        try await replacingLibrarySkills(copies) { try await self.store.save(saved) }
        return adopted
    }

    public func copyLibrary(to destination: URL) async throws {
        let source = store.root.standardizedFileURL
        let target = destination.standardizedFileURL
        guard source != target else { return }
        guard !target.path.hasPrefix(source.path + "/") else { throw SkillboxError.unsafePath("nowy folder nie może znajdować się wewnątrz obecnej biblioteki") }
        try fm.createDirectory(at: target, withIntermediateDirectories: true)
        let existing = try fm.contentsOfDirectory(at: target, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent != ".DS_Store" }
        guard existing.isEmpty else { throw SkillboxError.invalidInput("wybrany folder nie jest pusty") }
        // The folder was empty, so everything copied into it is ours to take back. A half-made
        // copy would hold `mcp.json` outside any backup and block the next attempt as "not empty".
        var copied: [URL] = []
        do {
            for item in try fm.contentsOfDirectory(at: source, includingPropertiesForKeys: nil) {
                let destination = target.appending(path: item.lastPathComponent)
                try fm.copyItem(at: item, to: destination)
                copied.append(destination)
            }
        } catch {
            var report = RollbackReport()
            for item in copied.reversed() { report.attempt(item.path) { try fm.removeItem(at: item) } }
            throw report.error(after: error)
        }
    }

    public func syncProject(id: UUID, dryRun: Bool = false) async throws -> [Tool: SyncResult] {
        let config = try await store.configuration()
        guard let project = config.resolvedProjects.first(where: { $0.id == id }) else { throw SkillboxError.projectNotFound(id.uuidString) }
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: project.path, isDirectory: &isDirectory), isDirectory.boolValue else { throw SkillboxError.projectNotFound(project.path) }
        let catalog = try await store.catalog()
        let selected = Self.selectedSkills(in: catalog, for: project)
        var results: [Tool: SyncResult] = [:]
        for tool in project.tools {
            let target = try Self.managedTarget(project: URL(fileURLWithPath: project.path), tool: tool)
            results[tool] = try await sync(skills: selected, to: target, dryRun: dryRun)
        }
        // A tool unticked in the project keeps its manifest until this cleanup runs; syncing an
        // empty selection into its target removes everything the manifest lists and the manifest
        // itself, instead of leaving orphaned files in the repository.
        for tool in try Self.abandonedTools(project: project, among: config.activeTools) {
            let target = try Self.managedTarget(project: URL(fileURLWithPath: project.path), tool: tool)
            results[tool] = try await sync(skills: [], to: target, dryRun: dryRun)
        }
        return results
    }

    public func syncGlobal(tool: Tool, skillIDs: [String], tags: [String] = [], excluding excluded: [String] = [], dryRun: Bool = false, home: URL = FileManager.default.homeDirectoryForCurrentUser) async throws -> SyncResult {
        let selected = try await selectedSkills(ids: skillIDs, tags: tags, excluding: excluded)
        return try await sync(skills: selected, to: tool.globalSkillsURL(home: home), dryRun: dryRun)
    }

    /// Manifest of skills Agentbox owns inside one target directory.
    ///
    /// Version 2 records when each skill was last written. Version 3 adds what was written — a
    /// digest of each directory — because a timestamp cannot tell a skill edited in the project
    /// from one edited straight in the library folder, and adoption needs exactly that answer.
    /// Version 1 was a bare `["id", ...]` array and still decodes; its entries get `distantPast`,
    /// so the first sync after upgrading reports them as outdated once.
    struct SkillManifest: Codable {
        static let currentVersion = 3
        var version = currentVersion
        var skills: [String: Date] = [:]
        var digests: [String: String]?
    }

    /// The manifest of one target. A missing file means nothing is managed; anything else that
    /// cannot be read is an error, never an empty manifest: treating a damaged file as "nothing is
    /// ours" turned managed skills into conflicts, skipped their cleanup and overwrote the file.
    ///
    /// Entries are input — `.claude/skills/` is committed, so the file can arrive from a cloned
    /// repository — and one that cannot be a skill directory stops the operation.
    static func skillManifest(at target: URL) throws -> SkillManifest {
        let url = target.appending(path: ".skillbox.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return SkillManifest() }
        let data: Data
        do { data = try Data(contentsOf: url) } catch {
            throw SkillboxError.unsafePath("nie można odczytać \(url.path): \(error.localizedDescription)")
        }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let manifest: SkillManifest
        if let decoded = try? decoder.decode(SkillManifest.self, from: data) {
            guard (1...SkillManifest.currentVersion).contains(decoded.version) else {
                throw SkillboxError.unsafePath("\(url.path) ma nieobsługiwaną wersję \(decoded.version) — zaktualizuj Agentbox")
            }
            manifest = decoded
        } else if let legacy = try? JSONDecoder().decode([String].self, from: data) {
            guard Set(legacy).count == legacy.count else {
                throw SkillboxError.unsafePath("\(url.path) wymienia ten sam skill więcej niż raz")
            }
            manifest = SkillManifest(version: 1, skills: Dictionary(uniqueKeysWithValues: legacy.map { ($0, Date.distantPast) }))
        } else {
            throw SkillboxError.unsafePath("\(url.path) jest uszkodzony — Agentbox nie wie, które skille w \(target.path) do niego należą. Usuń lub popraw plik, zanim zsynchronizujesz projekt")
        }
        if let unsafeID = manifest.skills.keys.sorted().first(where: { !isSafeSkillID($0) }) {
            throw SkillboxError.unsafePath("\(url.path): wpis `\(unsafeID)` nie jest nazwą katalogu skilla")
        }
        return manifest
    }

    /// The text of a file that may not exist yet.
    ///
    /// A file that exists but cannot be read as UTF-8 is an error, never an empty string. Every
    /// caller here goes on to *rewrite* what it just read, so starting from `""` silently replaces
    /// the user's content with ours — the same mistake that once deleted an unreadable `AGENTS.md`,
    /// hiding in `.gitignore`, `.codex/config.toml` and `.git/info/exclude` as well.
    static func existingText(at url: URL) throws -> String {
        guard FileManager.default.fileExists(atPath: url.path) else { return "" }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            throw SkillboxError.unsafePath("nie można odczytać \(url.path) jako tekstu UTF-8 — Agentbox nie nadpisze pliku, którego nie rozumie")
        }
        return text
    }

    /// The directory one tool's skills occupy in a project, checked to be genuinely inside it.
    ///
    /// Validating the *name* of a manifest entry is not enough: `.claude/skills` can itself be a
    /// symbolic link pointing somewhere else entirely, and then a perfectly ordinary entry like
    /// `demo` resolves outside the project and gets removed. Both ends are resolved before they are
    /// compared, because macOS hands out `/tmp` for `/private/tmp` and that alone is not an escape.
    ///
    /// Deliberately not applied to `~/.claude/skills` and its siblings: symlinking those into a
    /// dotfiles repository is a normal thing to do, and there is no enclosing project to leave.
    static func managedTarget(project: URL, tool: Tool) throws -> URL {
        let target = project.appending(path: tool.projectSkillsPath)
        let resolvedProject = project.resolvingSymlinksInPath().standardizedFileURL.path
        let resolved = target.resolvingSymlinksInPath().standardizedFileURL.path
        guard resolved == resolvedProject || resolved.hasPrefix(resolvedProject + "/") else {
            throw SkillboxError.unsafePath("\(target.path) prowadzi poza projekt (\(resolved)) — Agentbox nie zapisze ani nie usunie niczego w tym miejscu")
        }
        return target
    }

    /// A manifest entry names one directory sitting directly inside the target — never a path.
    ///
    /// Nothing Agentbox writes could be anything else, but `.skillbox.json` lives in
    /// `.claude/skills/`, which teams commit, so the file can arrive from a cloned repository. An
    /// entry like `../../victim` would otherwise be joined to the target and handed straight to
    /// `removeItem`, deleting a directory that has nothing to do with skills.
    static func isSafeSkillID(_ id: String) -> Bool {
        !id.isEmpty && !id.hasPrefix(".") && id == URL(fileURLWithPath: "/tmp").appending(path: id).lastPathComponent
    }

    /// What a skill directory holds, or `nil` when it cannot be read as a skill tree.
    static func skillDigest(_ directory: URL) -> String? { try? SkillTree.read(directory).digest }

    static func writeSkillManifest(_ skills: [Skill], to target: URL) throws {
        var digests: [String: String] = [:]
        for skill in skills { digests[skill.id] = skillDigest(target.appending(path: skill.id)) }
        try writeSkillManifest(SkillManifest(skills: Dictionary(uniqueKeysWithValues: skills.map { ($0.id, $0.updatedAt) }), digests: digests), to: target)
    }

    private static func writeSkillManifest(_ manifest: SkillManifest, to target: URL) throws {
        var manifest = manifest
        manifest.version = SkillManifest.currentVersion
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(manifest).write(to: target.appending(path: ".skillbox.json"), options: .atomic)
    }

    static func managedSkillIDs(at target: URL) throws -> Set<String> { Set(try skillManifest(at: target).skills.keys) }

    /// Records a new timestamp and digest for one skill in a target's manifest, leaving every other
    /// entry exactly as it was. Used after adopting a change back from a project, where only that
    /// one skill's bookkeeping moved.
    static func restampSkillManifest(_ skillID: String, at target: URL, to date: Date) throws {
        var manifest = try skillManifest(at: target)
        guard manifest.skills[skillID] != nil else { return }
        manifest.skills[skillID] = date
        var digests = manifest.digests ?? [:]
        digests[skillID] = skillDigest(target.appending(path: skillID))
        manifest.digests = digests
        try writeSkillManifest(manifest, to: target)
    }

    /// A directory that exists in the target but is not listed in the Agentbox manifest belongs
    /// to the user. Replacing it would destroy hand-written skills, so synchronization stops
    /// instead — the same rule that already protects unmanaged MCP entries.
    ///
    /// The one exception is a directory whose content is byte-identical to the library copy:
    /// that is exactly what `Przejmij skille z projektu` leaves behind, and replacing identical
    /// bytes destroys nothing, so the sync takes it over instead of blocking the very project the
    /// skill was adopted from.
    static func assertNoUnmanagedSkillConflict(ids: [String], target: URL, managed: Set<String>, library: URL) throws {
        let fm = FileManager.default
        for id in ids where !managed.contains(id) && fm.fileExists(atPath: target.appending(path: id).path) {
            guard !directoryMatches(library.appending(path: id), target.appending(path: id)) else { continue }
            throw SkillboxError.skillConflict("\(id) istnieje w \(target.path) i nie jest zarządzany przez Agentbox")
        }
    }

    /// `libraryTrees` are library skills already read by the caller; a skill missing from it could
    /// not be read and counts as outdated, exactly like a failed comparison.
    static func skillPreview(tool: Tool, target: URL, current: [Skill], library: URL, libraryTrees: [String: SkillTree]? = nil) throws -> SkillSyncPreview {
        let manifest = try skillManifest(at: target)
        let previous = Set(manifest.skills.keys)
        let ids = Set(current.map(\.id))
        try assertNoUnmanagedSkillConflict(ids: Array(ids), target: target, managed: previous, library: library)
        let fm = FileManager.default
        // Outdated means the library copy moved on, or the directory disappeared from the project.
        // `updatedAt` only moves when Agentbox edits the skill; a file changed straight in the
        // library folder (a script, not `SKILL.md`) keeps it, so the bytes are compared as well.
        let outdated = current.filter { skill in
            guard let written = manifest.skills[skill.id] else { return false }
            if !fm.fileExists(atPath: target.appending(path: skill.id).path) { return true }
            let copy = target.appending(path: skill.id)
            let matches = libraryTrees.map { trees in trees[skill.id].map { (try? SkillTree.read(copy)) == $0 } ?? false }
                ?? directoryMatches(library.appending(path: skill.id), copy)
            return skill.updatedAt > written || !matches
        }
        return SkillSyncPreview(
            tool: tool,
            target: target.path,
            added: Array(ids.subtracting(previous)).sorted(),
            updated: outdated.map(\.id).sorted(),
            removed: Array(previous.subtracting(ids)).sorted()
        )
    }

    func selectedSkills(ids: [String], tags: [String], excluding excluded: [String] = []) async throws -> [Skill] {
        let excludedIDs = Set(excluded)
        // Lowercased at comparison too, so selections saved before normalization keep working.
        let wanted = Set(tags.map { $0.lowercased() })
        return try await store.catalog().skills
            .filter { ids.contains($0.id) || !wanted.isDisjoint(with: $0.tags.map { $0.lowercased() }) }
            .filter { !excludedIDs.contains($0.id) }
    }

    static func selectedSkills(in catalog: Catalog, for project: Project) -> [Skill] {
        let excluded = Set(project.excludedSkillIDs ?? [])
        let wanted = Set(project.tags.map { $0.lowercased() })
        return catalog.skills
            .filter { project.skillIDs.contains($0.id) || !wanted.isDisjoint(with: $0.tags.map { $0.lowercased() }) }
            .filter { !excluded.contains($0.id) }
    }

    private func sync(skills: [Skill], to target: URL, dryRun: Bool) async throws -> SyncResult {
        guard target.pathComponents.contains("skills"), target.path != "/" else { throw SkillboxError.unsafePath(target.path) }
        let previous = try Self.managedSkillIDs(at: target)
        let current = skills.map(\.id).sorted(); var result = SyncResult()
        // Checked before the first removal so a conflict never leaves a half-synchronized target.
        try Self.assertNoUnmanagedSkillConflict(ids: current, target: target, managed: previous, library: await store.skillsDirectory)
        for stale in previous.subtracting(current) {
            result.removed.append(stale)
            let staleURL = target.appending(path: stale)
            if !dryRun, fm.fileExists(atPath: staleURL.path) { try fm.removeItem(at: staleURL) }
        }
        for skill in skills {
            result.copied.append(skill.id)
            if !dryRun { try fm.createDirectory(at: target, withIntermediateDirectories: true); try copyReplacing(from: await store.skillsDirectory.appending(path: skill.id), to: target.appending(path: skill.id)) }
        }
        if !dryRun {
            // An empty selection leaves no manifest behind: a target holding nothing managed is
            // the user's directory again, and a manifest-only directory would be clutter in
            // every repository that never chose any skills.
            if skills.isEmpty {
                let manifest = target.appending(path: ".skillbox.json")
                if fm.fileExists(atPath: manifest.path) { try fm.removeItem(at: manifest) }
                // An emptied directory Agentbox created is clutter worth taking away — but a
                // symbolic link is the user's own construction, most often `~/.claude/skills`
                // pointing into a dotfiles repository. Removing it would quietly dismantle their
                // setup and leave the link to be recreated by hand.
                let isSymlink = (try? fm.attributesOfItem(atPath: target.path)[.type] as? FileAttributeType) == .typeSymbolicLink
                if !isSymlink, let leftovers = try? fm.contentsOfDirectory(atPath: target.path), leftovers.allSatisfy({ $0 == ".DS_Store" }) {
                    try? fm.removeItem(at: target)
                }
            } else {
                try fm.createDirectory(at: target, withIntermediateDirectories: true)
                try Self.writeSkillManifest(skills, to: target)
            }
        }
        return result
    }

    static func isAllowedGitLocation(_ value: String) -> Bool {
        guard !value.hasPrefix("-") else { return false }
        if value.range(of: "^[^@\\s]+@[^:\\s]+:.+$", options: .regularExpression) != nil { return true }
        guard let scheme = URL(string: value)?.scheme?.lowercased() else { return false }
        return ["https", "http", "ssh", "git", "file"].contains(scheme)
    }

    /// Whether two Git source locations are the same repository, ignoring the surface differences
    /// that show up depending on how a URL was copied — a trailing slash, or a `.git` suffix GitHub
    /// includes in its "Copy" button but not in the address bar. Comparing raw strings here made
    /// re-adding a repository with an equivalent-but-differently-typed URL look like a foreign
    /// source, which turned an ordinary re-import into a hard conflict.
    private static func sameGitLocation(_ a: String, _ b: String) -> Bool {
        func normalized(_ value: String) -> String {
            var trimmed = value.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if trimmed.hasSuffix(".git") { trimmed = String(trimmed.dropLast(4)) }
            return trimmed
        }
        return normalized(a) == normalized(b)
    }

    private static func defaultSkillID(relative: String?, candidate: URL, repository: String) -> String {
        let repositoryName: String = {
            if let parsed = URL(string: repository), !parsed.lastPathComponent.isEmpty { return parsed.lastPathComponent }
            let tail = repository.split(separator: "/").last.map(String.init) ?? candidate.lastPathComponent
            return tail.split(separator: ":").last.map(String.init) ?? tail
        }()
        let base = relative == nil ? repositoryName : candidate.lastPathComponent
        let withoutGit = base.hasSuffix(".git") ? String(base.dropLast(4)) : base
        return withoutGit.lowercased().replacingOccurrences(of: " ", with: "-")
    }

    static func normalizeGitInput(url: String, subpath: String?, branch: String?) -> (url: String, subpath: String?, branch: String?) {
        guard let parsed = URL(string: url), parsed.host?.lowercased() == "github.com" else { return (url, subpath, branch) }
        let parts = parsed.pathComponents.filter { $0 != "/" }
        guard parts.count >= 5, parts[2] == "tree" else { return (url, subpath, branch) }
        let repository = parts[1].hasSuffix(".git") ? parts[1] : parts[1] + ".git"
        let cloneURL = "https://github.com/\(parts[0])/\(repository)"
        let detectedPath = parts.dropFirst(4).joined(separator: "/")
        return (cloneURL, subpath ?? (detectedPath.isEmpty ? nil : detectedPath), branch ?? parts[3])
    }

    func copyReplacing(from source: URL, to destination: URL) throws {
        guard fm.fileExists(atPath: source.path) else { throw SkillboxError.invalidSkill(source.path) }
        let staging = destination.deletingLastPathComponent().appending(path: ".skillbox-stage-\(UUID().uuidString)")
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.copyItem(at: source, to: staging)
        // A library written before 0.29.0 can still hold a repository's `.git` inside a skill; it
        // must not reach the project, where Git records it as an embedded repository.
        let embedded = staging.appending(path: ".git")
        do { if fm.fileExists(atPath: embedded.path) { try fm.removeItem(at: embedded) } }
        catch { var report = RollbackReport(); report.attempt(staging.path) { try fm.removeItem(at: staging) }; throw report.error(after: error) }
        let previous = destination.deletingLastPathComponent().appending(path: ".skillbox-previous-\(UUID().uuidString)")
        let existed = fm.fileExists(atPath: destination.path)
        if existed { try fm.moveItem(at: destination, to: previous) }
        do {
            try fm.moveItem(at: staging, to: destination)
        } catch {
            try? fm.removeItem(at: staging)
            var report = RollbackReport()
            if existed, fm.fileExists(atPath: previous.path) {
                report.attempt(destination.path) { try fm.moveItem(at: previous, to: destination) }
            }
            throw report.error(after: error, keeping: report.succeeded ? nil : previous.path)
        }
        // Reported rather than swallowed: the old version would stay in the user's repository.
        if existed {
            do { try fm.removeItem(at: previous) }
            catch { throw SkillboxError.commandFailed("nie można usunąć poprzedniej wersji \(previous.path): \(error.localizedDescription)") }
        }
    }
}
