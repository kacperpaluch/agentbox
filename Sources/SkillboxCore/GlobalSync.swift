import Foundation

/// Skills and the instructions document shared by every session of a tool, written to the
/// per-user skill directory (`Tool.globalSkillsURL`) and instructions file (`Tool.globalDocURL`).
///
/// The Mac itself is just another place attachments land, so it has no selection type of its own —
/// it is `SelectionTarget.global`, read and written like a project or a folder, and stored with
/// the others in `selections.json` under the key `"global"`.
///
/// MCP servers are not synchronized globally: `~/.codex/config.toml` and Claude Code's user scope
/// are files Agentbox deliberately never writes (see `ClientServersView`). The server fields of a
/// global selection are therefore ignored here rather than silently half-applied.
extension SkillboxService {
    /// `selection` previews a choice that is not saved yet — the CLI's `--dry-run` and the editor's
    /// unsaved checkboxes. Without it the stored choice is previewed.
    public func previewGlobalSync(selection draft: AttachmentSelection? = nil, home: URL = FileManager.default.homeDirectoryForCurrentUser) async throws -> [SkillSyncPreview] {
        let chosen = try await globalSelectionForSync(draft)
        let current = try await selectedSkills(ids: chosen.skillIDs)
        let library = await store.skillsDirectory
        return try chosen.tools.map { tool in
            try Self.skillPreview(tool: tool, target: tool.globalSkillsURL(home: home), current: current, library: library)
        }
    }

    /// One entry per client whose user-level instructions file the Mac's document reaches: every
    /// enabled client when a document is chosen, plus any client still holding a document Agentbox
    /// wrote there before. A client with neither is not read at all.
    public func previewGlobalDocs(selection draft: AttachmentSelection? = nil, home: URL = FileManager.default.homeDirectoryForCurrentUser) async throws -> [GlobalDocPreview] {
        try await globalDocPlans(draft, home: home).map { plan in
            GlobalDocPreview(tool: plan.tool, file: plan.preview.file, docID: plan.docID, added: plan.preview.added, removed: plan.preview.removed, changed: Self.changes(plan.preview))
        }
    }

    private func globalDocPlans(_ draft: AttachmentSelection?, home: URL) async throws -> [(tool: Tool, preview: DocPreview, docID: String?)] {
        let chosen = try await globalSelectionForSync(draft)
        let doc = try Self.resolvedDoc(chosen, docs: try await store.docsConfiguration().docs, place: "Tego Maca")
        var plans: [(tool: Tool, preview: DocPreview, docID: String?)] = []
        for tool in try await enabledTools() {
            let file = tool.globalDocURL(home: home)
            guard doc != nil || DocsRenderer.hasManifest(file.deletingLastPathComponent()) else { continue }
            plans.append((tool, try DocsRenderer.preview(globalFile: file, doc: doc), doc?.id))
        }
        return plans
    }

    /// Hooks for every session of Claude Code and Codex: `~/.claude/settings.json` and
    /// `~/.codex/hooks.json`. Only the groups Agentbox wrote change; a group edited there by hand is
    /// replaced, like a skill copy in a user directory, and the preview names it first.
    public func previewGlobalHooks(selection draft: AttachmentSelection? = nil, home: URL = FileManager.default.homeDirectoryForCurrentUser) async throws -> [HookPreview] {
        let chosen = try await globalSelectionForSync(draft)
        return try HookRenderer.previews(HookRenderer.globalTargets(home: home, tools: chosen.tools), hooks: try await assignedHooks(chosen))
    }

    /// Whether writing `preview` would change anything on disk, the manifest included.
    static func changes(_ preview: DocPreview) -> Bool {
        guard !preview.leaveAsIs else { return false }
        if !preview.added.isEmpty || !preview.removed.isEmpty { return true }
        let path = preview.file
        guard FileManager.default.fileExists(atPath: path) else { return !preview.content.isEmpty }
        return preview.content.isEmpty || (try? String(contentsOf: URL(fileURLWithPath: path), encoding: .utf8)) != preview.content
    }

    /// The global choice with the Mac-wide client list, like `resolved(_ project:)` does for a
    /// project. Since 0.49.0 there is no separate client choice for this Mac either.
    private func globalSelectionForSync(_ draft: AttachmentSelection?) async throws -> AttachmentSelection {
        var chosen: AttachmentSelection
        if let draft { chosen = draft } else { chosen = try await selection(for: .global) }
        chosen.tools = try await enabledTools()
        return chosen
    }

    /// `SKILLBOX_HOME` swaps the library, not the home folder: a library opened that way still
    /// synchronizes `Ten Mac` into the real `~/.claude/skills` and the other user directories, and
    /// a test library's selection would remove the real library's skills from them. The window and
    /// `agentbox sync global` both refuse through this before anything is written.
    public static func requireUserDirectoriesWritable(libraryOverridden: Bool) throws {
        guard libraryOverridden else { return }
        throw SkillboxError.invalidInput("biblioteka jest otwarta przez SKILLBOX_HOME. Zapis do katalogów użytkownika jest zablokowany. Podgląd działa. Aby zapisać zmiany, uruchom Agentbox bez SKILLBOX_HOME.")
    }

    /// Applies the stored selection. Every tool is previewed first, so an unmanaged skill directory
    /// in any target stops the run before the first write — and every target is copied aside
    /// first, so a client that refuses the write puts the ones already written back.
    @discardableResult
    public func syncGlobalSelection(home: URL = FileManager.default.homeDirectoryForCurrentUser) async throws -> [SkillSyncPreview] {
        let previews = try await previewGlobalSync(home: home)
        // Planned before the first write, so a conflicting instructions file stops the skills too.
        let docPlans = try await globalDocPlans(nil, home: home)
        let hookPreviews = try await previewGlobalHooks(home: home)
        let chosen = try await globalSelectionForSync(nil)
        let selected = try await selectedSkills(ids: chosen.skillIDs)
        let current = selected.map(\.id)
        // A client whose copies already match the library is left alone: rewriting identical bytes
        // also copied every one of its skills aside first. The preview compares the bytes.
        let changed = Set(previews.filter { !$0.added.isEmpty || !$0.updated.isEmpty || !$0.removed.isEmpty }.map(\.tool))
        let written = chosen.tools.filter(changed.contains)
        let fm = FileManager.default
        let scratch = Self.scratchDirectory()
        try fm.createDirectory(at: scratch, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var keep = false
        defer { if !keep { try? fm.removeItem(at: scratch) } }
        var saved: [(target: URL, existed: Bool, entries: [(name: String, copy: URL?)])] = []
        for (index, tool) in written.enumerated() {
            let target = tool.globalSkillsURL(home: home)
            let names = Set(try Self.managedSkillIDs(at: target)).union(current).union([".skillbox.json"])
            var entries: [(name: String, copy: URL?)] = []
            for name in names.sorted() {
                let item = target.appending(path: name)
                guard fm.fileExists(atPath: item.path) else { entries.append((name, nil)); continue }
                let copy = scratch.appending(path: "\(index)/\(name)")
                try fm.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: item, to: copy)
                entries.append((name, copy))
            }
            saved.append((target, fm.fileExists(atPath: target.path), entries))
        }
        for (offset, plan) in docPlans.enumerated() {
            let file = URL(fileURLWithPath: plan.preview.file)
            let target = file.deletingLastPathComponent()
            var entries: [(name: String, copy: URL?)] = []
            // The file itself and the folder holding its manifest.
            for name in [file.lastPathComponent, ".skillbox"] {
                let item = target.appending(path: name)
                guard (try? fm.attributesOfItem(atPath: item.path)) != nil else { entries.append((name, nil)); continue }
                let copy = scratch.appending(path: "doc-\(offset)/\(name)")
                try fm.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: item, to: copy)
                entries.append((name, copy))
            }
            saved.append((target, fm.fileExists(atPath: target.path), entries))
        }
        do {
            for tool in written {
                try Self.injectedFailure?("global:\(tool.rawValue)")
                _ = try await syncGlobal(tool: tool, skillIDs: chosen.skillIDs, home: home)
            }
            for plan in docPlans {
                try Self.injectedFailure?("global-doc:\(plan.tool.rawValue)")
                try DocsRenderer.apply(previews: [plan.preview], project: URL(fileURLWithPath: plan.preview.file).deletingLastPathComponent())
            }
            // Last, because it puts its own files back when it fails and the catch below then
            // undoes the skills and documents written before it.
            try HookRenderer.apply(hookPreviews, history: mcpHistoryDirectory)
        } catch {
            var report = RollbackReport()
            for target in saved.reversed() {
                for entry in target.entries {
                    let item = target.target.appending(path: entry.name)
                    report.attempt(item.path) {
                        if (try? fm.attributesOfItem(atPath: item.path)) != nil { try fm.removeItem(at: item) }
                        if let copy = entry.copy {
                            try fm.createDirectory(at: target.target, withIntermediateDirectories: true)
                            try fm.copyItem(at: copy, to: item)
                        }
                    }
                }
                if !target.existed, let leftovers = try? fm.contentsOfDirectory(atPath: target.target.path), leftovers.allSatisfy({ $0 == ".DS_Store" }) {
                    try? fm.removeItem(at: target.target)
                }
            }
            keep = !report.succeeded
            throw report.error(after: error, keeping: keep ? scratch.path : nil)
        }
        // Only the manifest's bookkeeping moves for an unchanged client, as for a project that is up
        // to date: an older manifest gets its digests, so a later edit of a copy can be recognised.
        if !selected.isEmpty {
            for tool in chosen.tools where !changed.contains(tool) { try Self.writeSkillManifest(selected, to: tool.globalSkillsURL(home: home)) }
        }
        return previews
    }
}
