import CryptoKit
import Foundation

public struct SkillFileChange: Identifiable, Sendable {
    public let path: String
    public let kind: String
    public let oldText: String?
    public let newText: String?
    public let note: String
    public var id: String { path }
}

/// Immutable bytes, not a branch name that could move between preview and acceptance.
public struct SkillUpdatePreview: Identifiable, Sendable {
    public let skill: Skill
    public let revision: String?
    public let changes: [SkillFileChange]
    public let usage: UsageReport
    /// The library copy had its own edits, and the new version is upstream's with them merged in.
    public var mergedLocalChanges = false
    /// What the audit finds in the version that would be written — shown before it is accepted.
    public var findings: [AuditFinding] = []
    /// A critical finding: the update waits for an explicit decision instead of being taken by default.
    public var isBlocked: Bool { findings.contains { $0.severity == .critical } }
    let library: URL
    let before: SkillTree
    let after: SkillTree
    public var id: String { skill.id }
}

/// A skill folder that appeared in a source repository after its skills were imported.
public struct UpstreamSkill: Codable, Hashable, Identifiable, Sendable {
    public let location: String
    public let branch: String?
    /// The folder in the repository, `.` for a skill at its root.
    public let path: String
    public var id: String { "\(location)#\(branch ?? "")#\(path)" }
    public var repository: String { SkillSource(kind: .git, location: location).repositoryName ?? location }
    public var name: String { path == "." ? repository : String(path.split(separator: "/").last ?? Substring(path)) }
}

/// Every skill folder one clone of a repository held, so the next check can tell new ones apart.
public struct UpstreamScan: Hashable, Sendable {
    public let location: String
    public let branch: String?
    public let paths: [String]
}

public struct SkillUpdatePlan: Identifiable, Sendable {
    public let id = UUID()
    public let updates: [SkillUpdatePreview]
    public let unchanged: [String]
    public let failed: [SkippedSkill]
    /// Skills added to a source repository since the last import or update from it.
    public var newUpstream: [UpstreamSkill] = []
    /// Library skills whose folder their repository no longer has.
    public var removedUpstream: [String] = []
    /// Failed because the library's own edits could not be kept; `overwrite` would update them.
    public var overwritable: [String] = []
    public var scans: [UpstreamScan] = []
    public var blocked: [SkillUpdatePreview] { updates.filter(\.isBlocked) }
}

/// Where a local skill's recorded source stands. Skills written in Agentbox point at their own
/// library folder, and a source in a temporary folder disappears with it — neither has anything
/// to update from.
public enum LocalSourceState: Equatable, Sendable { case library, missing, folder }

extension SkillSource {
    /// `nil` for a Git source.
    public func localState(skillsDirectory: URL) -> LocalSourceState? {
        guard kind == .local else { return nil }
        let path = URL(fileURLWithPath: location).resolvingSymlinksInPath().standardizedFileURL.path
        let library = skillsDirectory.resolvingSymlinksInPath().standardizedFileURL.path
        if path == library || path.hasPrefix(library + "/") { return .library }
        return FileManager.default.fileExists(atPath: path) ? .folder : .missing
    }
}

/// ponytail: preview bytes stay in memory; use private disk staging if skill collections become too large.
struct SkillTree: Equatable, Sendable {
    struct Entry: Equatable, Sendable {
        enum Kind: Sendable { case directory, file, link }
        let kind: Kind
        let data: Data
        let permissions: Int
        var text: String? { kind == .directory ? nil : String(data: data, encoding: .utf8).flatMap { $0.contains("\0") ? nil : $0 } }
    }
    let entries: [String: Entry]
    var rootPermissions: Int = 0o755

    /// A stable fingerprint of everything `==` compares, small enough to keep in a manifest.
    var digest: String {
        var hasher = SHA256()
        func add(_ data: Data) { withUnsafeBytes(of: UInt64(data.count).bigEndian) { hasher.update(bufferPointer: $0) }; hasher.update(data: data) }
        add(Data(String(rootPermissions).utf8))
        for path in entries.keys.sorted() {
            guard let entry = entries[path] else { continue }
            add(Data(path.utf8))
            add(Data("\(entry.kind)|\(entry.permissions)".utf8))
            add(entry.data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func read(_ root: URL) throws -> SkillTree {
        let fm = FileManager.default
        let attributes = try fm.attributesOfItem(atPath: root.path)
        guard attributes[.type] as? FileAttributeType == .typeDirectory else { throw SkillboxError.unsafePath(root.path) }
        let mode = (attributes[.posixPermissions] as? NSNumber)?.intValue ?? 0o755
        let base = root.resolvingSymlinksInPath().standardizedFileURL.path
        var entries: [String: Entry] = [:]
        func visit(_ directory: URL, prefix: String) throws {
            for file in try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
                // Git's checkout metadata, Finder's metadata and the bytecode Python leaves behind
                // when a skill's script runs are not skill resources. Counting `__pycache__` would
                // make every project whose agent ran a script look edited by the user.
                guard ![".git", ".DS_Store", "__pycache__"].contains(file.lastPathComponent) else { continue }
                let path = prefix + file.lastPathComponent
                let attrs = try fm.attributesOfItem(atPath: file.path)
                let resolved = file.resolvingSymlinksInPath().standardizedFileURL.path
                guard resolved.hasPrefix(base + "/") else { throw SkillboxError.unsafePath(file.path) }
                let mode = (attrs[.posixPermissions] as? NSNumber)?.intValue ?? 0o644
                switch attrs[.type] as? FileAttributeType {
                case .typeDirectory:
                    entries[path] = Entry(kind: .directory, data: Data(), permissions: mode)
                    try visit(file, prefix: path + "/")
                case .typeRegular:
                    entries[path] = Entry(kind: .file, data: try Data(contentsOf: file), permissions: mode)
                case .typeSymbolicLink:
                    let destination = try fm.destinationOfSymbolicLink(atPath: file.path)
                    guard !destination.hasPrefix("/") else { throw SkillboxError.unsafePath(file.path) }
                    entries[path] = Entry(kind: .link, data: Data(destination.utf8), permissions: 0)
                default: throw SkillboxError.unsafePath("nieobsługiwany typ pliku: \(file.path)")
                }
            }
        }
        try visit(root, prefix: "")
        return SkillTree(entries: entries, rootPermissions: mode)
    }

    func write(to root: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        for path in entries.keys.sorted() {
            guard let entry = entries[path] else { continue }
            let file = root.appending(path: path)
            switch entry.kind {
            case .directory: try fm.createDirectory(at: file, withIntermediateDirectories: true)
            case .file: try entry.data.write(to: file, options: .atomic)
            case .link: try fm.createSymbolicLink(atPath: file.path, withDestinationPath: String(decoding: entry.data, as: UTF8.self))
            }
        }
        // Set directory permissions last, so a read-only directory can still be populated.
        for path in entries.keys.sorted().reversed() {
            if let entry = entries[path], entry.kind != .link {
                try fm.setAttributes([.posixPermissions: entry.permissions], ofItemAtPath: root.appending(path: path).path)
            }
        }
        try fm.setAttributes([.posixPermissions: rootPermissions], ofItemAtPath: root.path)
    }

    func changes(to other: SkillTree) -> [SkillFileChange] {
        let rootChange = rootPermissions == other.rootPermissions ? [] : [SkillFileChange(path: ".", kind: "Zmiana", oldText: nil, newText: nil, note: "Uprawnienia katalogu skilla: \(String(rootPermissions, radix: 8)) → \(String(other.rootPermissions, radix: 8))")]
        return rootChange + Set(entries.keys).union(other.entries.keys).sorted().compactMap { path in
            let old = entries[path], new = other.entries[path]
            guard old != new else { return nil }
            var notes: [String] = []
            if old?.kind == .directory || new?.kind == .directory { notes.append("Katalog lub zmiana typu pliku") }
            if old?.kind == .link || new?.kind == .link { notes.append("Dowiązanie symboliczne — tekst pokazuje jego cel") }
            if old?.kind == .file && old?.text == nil || new?.kind == .file && new?.text == nil { notes.append("Plik binarny lub tekst poza UTF-8: \(old?.data.count ?? 0) → \(new?.data.count ?? 0) B") }
            if old?.permissions != new?.permissions { notes.append("Uprawnienia: \(old.map { String($0.permissions, radix: 8) } ?? "—") → \(new.map { String($0.permissions, radix: 8) } ?? "—")") }
            return SkillFileChange(path: path, kind: old == nil ? "Dodanie" : new == nil ? "Usunięcie" : "Zmiana", oldText: old?.text, newText: new?.text, note: notes.joined(separator: "; "))
        }
    }
}

extension SkillboxService {
    /// `overwrite` takes the source's version as it is, dropping edits made to the library copy.
    /// Without it those edits are merged with the source's changes, and a skill whose edits clash
    /// with them is reported as failed with the files that clash.
    public func previewSkillUpdates(ids: [String]? = nil, overwrite: Bool = false) async throws -> SkillUpdatePlan {
        let catalog = try await store.catalog()
        let skillsDirectory = await store.skillsDirectory
        let targets = catalog.skills.filter { ids?.contains($0.id) ?? ($0.source.kind == .git) }
        if let missing = ids?.first(where: { id in !catalog.skills.contains { $0.id == id } }) { throw SkillboxError.skillNotFound(missing) }
        // Disk identifiers are validated before they become paths, including failed groups.
        for skill in targets where !Self.isSafeSkillID(skill.id) { throw SkillboxError.unsafePath(skill.id) }
        var updates: [SkillUpdatePreview] = [], unchanged: [String] = [], failed: [SkippedSkill] = []
        var newUpstream: [UpstreamSkill] = [], removedUpstream: [String] = [], scans: [UpstreamScan] = [], overwritable: [String] = []
        func record(_ preview: SkillUpdatePreview) {
            if preview.changes.isEmpty { unchanged.append(preview.id) }
            else { updates.append(preview) }
        }
        for skill in targets where skill.source.kind == .local {
            switch skill.source.localState(skillsDirectory: skillsDirectory) {
            // Written in Agentbox: the library copy is the only copy there is.
            case .library: unchanged.append(skill.id)
            case .missing: failed.append(SkippedSkill(id: skill.id, reason: "źródło nie istnieje: \(skill.source.location)"))
            default:
                do { record(try await inspectedUpdate(skill, source: URL(fileURLWithPath: skill.source.location).resolvingSymlinksInPath(), revision: nil)) }
                catch { failed.append(SkippedSkill(id: skill.id, reason: error.localizedDescription)) }
            }
        }
        let groups = Dictionary(grouping: targets.filter { $0.source.kind == .git }) { "\($0.source.location)|\($0.source.branch ?? "")" }
        for key in groups.keys.sorted() {
            guard let group = groups[key], let first = group.first else { continue }
            let temp = Self.scratchDirectory(), bases = Self.scratchDirectory()
            defer { try? FileManager.default.removeItem(at: temp); try? FileManager.default.removeItem(at: bases) }
            do {
                guard Self.isAllowedGitLocation(first.source.location) else { throw SkillboxError.invalidSkill("niedozwolone źródło Git") }
                // A scan of the whole library asks the cheap question first. A repository whose head
                // still matches every stored revision has nothing new to show, and cloning it to
                // find that out cost a full checkout per repository on every "check for updates".
                // A named skill is always cloned and compared byte by byte, so an explicit request
                // still sees a library copy that drifted from its source without a new commit.
                if ids == nil, let remote = try Self.remoteHead(first.source), group.allSatisfy({ $0.source.revision == remote }) {
                    unchanged += group.map(\.id)
                    continue
                }
                var args = ["clone", "--depth", "1"]
                if let branch = first.source.branch { args += ["--branch", branch] }
                args += ["--", first.source.location, temp.path]
                _ = try ProcessRunner.run("/usr/bin/git", args)
                let revision = try ProcessRunner.run("/usr/bin/git", ["rev-parse", "HEAD"], cwd: temp)
                let scan = UpstreamScan(location: first.source.location, branch: first.source.branch, paths: try Self.skillPaths(in: temp))
                scans.append(scan)
                newUpstream += Self.newSkills(in: scan, catalog: catalog)
                for skill in group {
                    do {
                        let source = skill.source.subpath.map { temp.appending(path: $0) } ?? temp
                        let base = temp.resolvingSymlinksInPath().standardizedFileURL.path
                        let resolved = source.resolvingSymlinksInPath().standardizedFileURL.path
                        guard resolved == base || resolved.hasPrefix(base + "/") else { throw SkillboxError.unsafePath(skill.id) }
                        // The author moved or deleted the folder: not an error to retry, a skill to decide about.
                        if skill.source.subpath != nil, !FileManager.default.fileExists(atPath: source.path) {
                            removedUpstream.append(skill.id)
                            continue
                        }
                        record(try await inspectedUpdate(skill, source: source, revision: revision, clone: temp, bases: bases, overwrite: overwrite))
                    } catch {
                        if case SkillboxError.skillConflict = error { overwritable.append(skill.id) }
                        failed.append(SkippedSkill(id: skill.id, reason: error.localizedDescription))
                    }
                }
            } catch { failed += group.map { SkippedSkill(id: $0.id, reason: error.localizedDescription) } }
        }
        var plan = SkillUpdatePlan(updates: updates.sorted { $0.id < $1.id }, unchanged: unchanged.sorted(), failed: failed.sorted { $0.id < $1.id })
        plan.newUpstream = newUpstream.sorted { ($0.repository, $0.path) < ($1.repository, $1.path) }
        plan.removedUpstream = removedUpstream.sorted()
        plan.overwritable = overwritable.sorted()
        plan.scans = scans
        return plan
    }

    /// Remembers the skill folders each scanned repository holds. A repository seen for the first
    /// time gets its list without reporting anything; `markingNewAsSeen` also records the new
    /// folders a check reported, so they are offered once rather than on every check.
    public func recordUpstream(_ scans: [UpstreamScan], markingNewAsSeen: Bool) async throws {
        var catalog = try await store.catalog()
        guard Self.recordUpstream(scans, in: &catalog, markingNewAsSeen: markingNewAsSeen) else { return }
        try await store.save(catalog)
    }

    /// Whether anything changed, so a check that only confirmed what was known writes nothing.
    @discardableResult
    static func recordUpstream(_ scans: [UpstreamScan], in catalog: inout Catalog, markingNewAsSeen: Bool) -> Bool {
        var changed = false
        var records = catalog.upstream ?? []
        for scan in scans {
            if let index = records.firstIndex(where: { sameGitLocation($0.location, scan.location) && $0.branch == scan.branch }) {
                guard markingNewAsSeen else { continue }
                let known = Set(records[index].known).union(scan.paths).sorted()
                if known != records[index].known { records[index].known = known; changed = true }
            } else {
                records.append(UpstreamRecord(location: scan.location, branch: scan.branch, known: scan.paths.sorted()))
                changed = true
            }
        }
        if changed { catalog.upstream = records }
        return changed
    }

    /// Folders the repository holds now that were not there the last time it was recorded, and
    /// that no library skill comes from. A repository never recorded reports nothing.
    static func newSkills(in scan: UpstreamScan, catalog: Catalog) -> [UpstreamSkill] {
        guard let record = catalog.upstream?.first(where: { sameGitLocation($0.location, scan.location) && $0.branch == scan.branch }) else { return [] }
        let installed = Set(catalog.skills.filter { $0.source.kind == .git && sameGitLocation($0.source.location, scan.location) && $0.source.branch == scan.branch }.map { $0.source.subpath ?? "." })
        let known = Set(record.known)
        return scan.paths.filter { !known.contains($0) && !installed.contains($0) }
            .map { UpstreamSkill(location: scan.location, branch: scan.branch, path: $0) }
    }

    /// Every folder with a `SKILL.md` in a checkout, relative to it; `.` for the root.
    static func skillPaths(in clone: URL) throws -> [String] {
        let base = clone.resolvingSymlinksInPath().standardizedFileURL.path
        let walker = FileManager.default.enumerator(at: clone, includingPropertiesForKeys: nil)
        var paths: [String] = []
        while let file = walker?.nextObject() as? URL {
            if file.lastPathComponent == ".git" { walker?.skipDescendants(); continue }
            guard file.lastPathComponent == "SKILL.md" else { continue }
            let folder = file.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL.path
            if folder == base { paths.append(".") }
            else if folder.hasPrefix(base + "/") { paths.append(String(folder.dropFirst(base.count + 1))) }
        }
        return paths.sorted()
    }

    /// The remote's current revision for this source, or nil when the ref does not resolve.
    /// The full ref name: a bare `main` also matches `changeset-release/main`, which sorts first.
    /// A tag given as the branch resolves to nothing here, so it is cloned and compared instead.
    private static func remoteHead(_ source: SkillSource) throws -> String? {
        let output = try ProcessRunner.run("/usr/bin/git", ["ls-remote", source.location, source.branch.map { "refs/heads/\($0)" } ?? "HEAD"])
        return output.split(whereSeparator: \.isWhitespace).first.map(String.init)
    }

    /// `clone` and `bases` are given for a Git skill: the checkout of the new revision, and a folder
    /// that keeps the revision the library copy came from, fetched only when it is needed.
    private func inspectedUpdate(_ skill: Skill, source: URL, revision: String?, clone: URL? = nil, bases: URL? = nil, overwrite: Bool = true) async throws -> SkillUpdatePreview {
        let destination = try await checkedUpdateDestination(skill.id)
        let before = try SkillTree.read(destination), upstream = try SkillTree.read(source)
        guard upstream.entries["SKILL.md"]?.kind == .file else { throw SkillboxError.invalidSkill("brak zwykłego pliku SKILL.md: \(skill.id)") }
        var after = upstream, merged = false
        if !overwrite, before != upstream, let clone, let bases, let old = skill.source.revision {
            // The source has not moved: everything that differs is the library's own edit.
            let base = old == revision ? upstream : try Self.baseTree(skill, revision: old, clone: clone, into: bases)
            if before.entries != base.entries {
                let result = try Self.merge(base: base, mine: before, theirs: upstream)
                guard result.conflicts.isEmpty else {
                    throw SkillboxError.skillConflict("zmiany w bibliotece kolidują ze źródłem w: \(result.conflicts.joined(separator: ", ")) — popraw kopię w bibliotece albo zaktualizuj z nadpisaniem (agentbox update \(skill.id) --overwrite)")
                }
                after = result.tree
                merged = true
            }
        }
        var preview = SkillUpdatePreview(skill: skill, revision: revision, changes: before.changes(to: after), usage: try await usage(ofSkill: skill.id), library: store.root, before: before, after: after)
        preview.mergedLocalChanges = merged && !preview.changes.isEmpty
        preview.findings = SkillAudit.scan(skill: skill.id, tree: after)
        return preview
    }

    /// The skill as it was at `revision`, the common ancestor of the library copy and the source.
    private static func baseTree(_ skill: Skill, revision: String, clone: URL, into bases: URL) throws -> SkillTree {
        let checkout = bases.appending(path: revision)
        if !FileManager.default.fileExists(atPath: checkout.path) {
            do {
                _ = try ProcessRunner.run("/usr/bin/git", ["fetch", "--depth", "1", "origin", revision], cwd: clone)
                try FileManager.default.createDirectory(at: checkout, withIntermediateDirectories: true)
                let archive = bases.appending(path: "\(revision).tar")
                _ = try ProcessRunner.run("/usr/bin/git", ["archive", "-o", archive.path, revision], cwd: clone)
                _ = try ProcessRunner.run("/usr/bin/tar", ["-xf", archive.path, "-C", checkout.path])
            } catch {
                try? FileManager.default.removeItem(at: checkout)
                throw SkillboxError.skillConflict("nie można pobrać wersji \(revision.prefix(12)), od której pochodzi kopia w bibliotece, żeby zachować jej zmiany — zaktualizuj z nadpisaniem (agentbox update \(skill.id) --overwrite), jeśli jej nie zmieniałeś")
            }
        }
        let folder = skill.source.subpath.map { checkout.appending(path: $0) } ?? checkout
        guard FileManager.default.fileExists(atPath: folder.appending(path: "SKILL.md").path) else {
            throw SkillboxError.skillConflict("wersja \(revision.prefix(12)) nie ma tego skilla — zaktualizuj z nadpisaniem (agentbox update \(skill.id) --overwrite)")
        }
        return try SkillTree.read(folder)
    }

    /// A three-way merge of whole skill folders, file by file like `git merge`: a file only one
    /// side changed takes that side, a text file both changed is merged line by line, and anything
    /// else both changed — the same lines, a binary, a deletion against an edit — is a conflict.
    static func merge(base: SkillTree, mine: SkillTree, theirs: SkillTree) throws -> (tree: SkillTree, conflicts: [String]) {
        var entries: [String: SkillTree.Entry] = [:], conflicts: [String] = []
        let scratch = scratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }
        for path in Set(base.entries.keys).union(mine.entries.keys).union(theirs.entries.keys).sorted() {
            let b = base.entries[path], m = mine.entries[path], t = theirs.entries[path]
            if m == t { entries[path] = m; continue }
            if m == b { entries[path] = t; continue }
            if t == b { entries[path] = m; continue }
            guard let m, let t, m.kind == .file, t.kind == .file, m.text != nil, t.text != nil, b == nil || b?.text != nil else {
                conflicts.append(path); continue
            }
            try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
            let files = ["mine", "base", "theirs"].map { scratch.appending(path: $0) }
            try m.data.write(to: files[0]); try (b?.data ?? Data()).write(to: files[1]); try t.data.write(to: files[2])
            let result = try ProcessRunner.execute("/usr/bin/git", ["merge-file", "-q"] + files.map(\.path))
            guard result.status == 0 else {
                if result.status < 0 || result.status > 127 { throw SkillboxError.commandFailed(String(decoding: result.output, as: UTF8.self)) }
                conflicts.append(path); continue
            }
            let permissions = m.permissions == (b?.permissions ?? m.permissions) ? t.permissions : m.permissions
            entries[path] = SkillTree.Entry(kind: .file, data: try Data(contentsOf: files[0]), permissions: permissions)
        }
        // A file kept from one side inside a folder the other side removed still needs that folder.
        for path in entries.keys where entries[path]?.kind != .directory {
            var parent = (path as NSString).deletingLastPathComponent
            while !parent.isEmpty {
                if entries[parent] == nil { entries[parent] = SkillTree.Entry(kind: .directory, data: Data(), permissions: 0o755) }
                parent = (parent as NSString).deletingLastPathComponent
            }
        }
        let root = mine.rootPermissions == base.rootPermissions ? theirs.rootPermissions : mine.rootPermissions
        return (SkillTree(entries: entries, rootPermissions: root), conflicts)
    }

    private func checkedUpdateDestination(_ id: String) async throws -> URL {
        guard Self.isSafeSkillID(id) else { throw SkillboxError.unsafePath(id) }
        let base = await store.skillsDirectory.resolvingSymlinksInPath().standardizedFileURL
        let destination = base.appending(path: id)
        let type = try FileManager.default.attributesOfItem(atPath: destination.path)[.type] as? FileAttributeType
        guard type == .typeDirectory else { throw SkillboxError.unsafePath(destination.path) }
        guard destination.resolvingSymlinksInPath().deletingLastPathComponent().standardizedFileURL.path == base.path else { throw SkillboxError.unsafePath(destination.path) }
        return destination
    }

    @discardableResult
    public func applySkillUpdates(_ previews: [SkillUpdatePreview], applicationVersion: String = "CLI") async throws -> [Skill] {
        guard !previews.isEmpty else { return [] }
        guard Set(previews.map(\.id)).count == previews.count else { throw SkillboxError.invalidSkill("powtórzony skill w aktualizacji") }
        let fm = FileManager.default, scratch = Self.scratchDirectory()
        try fm.createDirectory(at: scratch, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var keep = false
        defer { if !keep { try? fm.removeItem(at: scratch) } }
        // Build every replacement before touching the originals.
        for preview in previews {
            guard preview.library == store.root else { throw SkillboxError.invalidSkill("podgląd pochodzi z innej biblioteki") }
            _ = try await checkedUpdateDestination(preview.id)
            try preview.after.write(to: scratch.appending(path: "new/\(preview.id)"))
        }
        _ = try await createFullBackup(applicationVersion: applicationVersion)
        var catalog = try await store.catalog()
        var targets: [URL] = []
        for preview in previews {
            let target = try await checkedUpdateDestination(preview.id)
            guard catalog.skills.first(where: { $0.id == preview.id }) == preview.skill,
                  try SkillTree.read(target) == preview.before else {
                throw SkillboxError.invalidSkill("\(preview.id) zmienił się od podglądu — sprawdź aktualizacje ponownie")
            }
            targets.append(target)
        }
        try fm.createDirectory(at: scratch.appending(path: "old"), withIntermediateDirectories: true)
        var moved: [(target: URL, saved: URL)] = [], installed = Set<URL>(), updated: [Skill] = []
        do {
            for (preview, target) in zip(previews, targets) {
                let saved = scratch.appending(path: "old/\(preview.id)")
                try fm.moveItem(at: target, to: saved)
                moved.append((target, saved))
                try fm.moveItem(at: scratch.appending(path: "new/\(preview.id)"), to: target)
                installed.insert(target)
                var skill = preview.skill
                skill.source.revision = preview.revision
                skill.updatedAt = .now
                catalog.skills[catalog.skills.firstIndex { $0.id == skill.id }!] = skill
                updated.append(skill)
            }
            try await store.save(catalog)
        } catch {
            var report = RollbackReport()
            for item in moved.reversed() {
                report.attempt(item.target.path) {
                    if installed.contains(item.target) { try fm.removeItem(at: item.target) }
                    try fm.moveItem(at: item.saved, to: item.target)
                }
            }
            keep = !report.succeeded
            throw report.error(after: error, keeping: keep ? scratch.path : nil)
        }
        return updated
    }
}
