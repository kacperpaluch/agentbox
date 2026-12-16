import Foundation

extension AgentboxCommand {
    static func sync(_ rest: [String], service: SkillboxService, args: [String], home: URL, environment: [String: String]) async throws -> [String] {
        guard let mode = rest.first else { throw UsageError(syncUsage) }
        let dry = args.contains("--dry-run")
        switch mode {
        case "project" where rest.count >= 2:
            let project = try await resolve(rest[1], service: service)
            guard dry else {
                return Self.lines(for: try await service.syncProjectTransaction(projectID: project.id, overwritingEdits: args.contains("--overwrite")))
            }
            let preview = try await service.previewProjectSync(projectID: project.id)
            return Self.lines(for: preview) + (preview.edits.isEmpty ? [] : ["Synchronizacja zatrzyma się na tych zmianach: agentbox project adopt-changes przejmie skille, --overwrite nadpisze wszystko."])
        case "global":
            let ids = csv("--skills", in: args)
            let docIDs = csv("--docs", in: args), noDoc = args.contains("--no-doc")
            let namesSkills = option("--skills", in: args) != nil
            let namesDoc = option("--docs", in: args) != nil || noDoc
            let namesHooks = option("--hooks", in: args) != nil
            var hookIDs: [UUID] = []
            for name in csv("--hooks", in: args) { hookIDs.append(try await resolveHook(name, service: service).id) }
            // The selection is replaced, so a mistyped id must stop it — like `mcp assign`.
            try SkillboxService.requireKnown(ids, among: try await service.listSkills().map(\.id), kind: "skille")
            try SkillboxService.requireKnown(docIDs, among: try await service.docsConfiguration().docs.map(\.id), kind: "dokumenty")
            guard docIDs.count <= 1 else { throw SkillboxError.docConflict("Ten Mac może mieć jeden dokument: \(docIDs.sorted().joined(separator: ", "))") }
            var draft: AttachmentSelection?
            if namesSkills || namesDoc || namesHooks {
                // Only what the command names changes.
                var selection = try await service.selection(for: .global)
                if namesSkills { selection.skillIDs = ids }
                if namesDoc { selection.docIDs = noDoc ? [] : docIDs }
                if namesHooks { selection.hookIDs = hookIDs }
                draft = selection
            }
            // The document plan comes first: once the sync has run, it would only say "bez zmian".
            let docs = try await service.previewGlobalDocs(selection: draft, home: home)
            let hooks = try await service.previewGlobalHooks(selection: draft, home: home)
            let previews: [SkillSyncPreview]
            var drifted: [String] = []
            if dry {
                // Synchronizing overwrites these copies; the preview is where that has to show.
                drifted = try await service.driftedGlobalSkills(home: home).map { "! \($0.tool.rawValue): \($0.skillID) zmieniony w \($0.path) — sync go nadpisze; agentbox global adopt-changes przejmie zmianę do biblioteki" }
                drifted += hooks.flatMap { preview in preview.edited.map { "! \(preview.tool.rawValue): hook \($0) zmieniony w \(preview.file) — sync go nadpisze" } }
                // A preview writes nothing, the selection included.
                previews = try await service.previewGlobalSync(selection: draft, home: home)
            } else {
                // Refused before the selection is saved, so a refused run changes nothing at all.
                try SkillboxService.requireUserDirectoriesWritable(libraryOverridden: environment["SKILLBOX_HOME"] != nil)
                if let draft { try await service.setSelection(draft, for: .global) }
                previews = try await service.syncGlobalSelection(home: home)
            }
            guard !previews.isEmpty || !docs.isEmpty || !hooks.isEmpty else { return ["Nic do synchronizacji"] }
            return previews.map { "\($0.tool.rawValue): +\($0.added.count) ~\($0.updated.count) -\($0.removed.count) → \($0.target)" }
                + docs.map { "\($0.tool.rawValue) dokument: \(Self.docState($0)) → \($0.file)" }
                + hooks.map { "\($0.tool.rawValue) hooki: " + ($0.changed ? "+\($0.added.count) ~\($0.updated.count) -\($0.removed.count)" : "bez zmian") + " → \($0.file)" } + drifted
        case "all":
            let missing = try await service.projectsWithoutFolder().map { "? \($0.name) — brak folderu, pominięto" }
            guard !dry else {
                let plans = try await service.previewAllProjectsSync()
                let lines = plans.flatMap { plan in ["\(plan.project.name):"] + Self.lines(for: plan.preview) + (plan.problem.map { ["  ✗ zablokowany: \($0)"] } ?? []) } + missing
                let blocked = plans.count { $0.problem != nil }
                guard blocked == 0 else { throw PartialFailure(lines: lines, errorDescription: "zablokowane: \(PolishNoun.project(blocked)); pozostałe zsynchronizują się bez nich") }
                return lines
            }
            let outcomes = try await service.syncAllProjectsTransactions()
            let lines = missing + outcomes.map(Self.line)
            return try requireAllSynced(lines, outcomes: outcomes)
        default: throw UsageError(syncUsage)
        }
    }

    static func line(for outcome: ProjectSyncOutcome) -> String {
        switch outcome.state {
        case .synced: "✓ \(outcome.plan.project.name)"
        case .upToDate: "= \(outcome.plan.project.name) — bez zmian"
        case .blocked(let reason): "✗ \(outcome.plan.project.name) — zablokowany, nic nie zapisano: \(reason)"
        case .failed(let reason): "✗ \(outcome.plan.project.name) — cofnięto: \(reason)"
        case .skipped: "– \(outcome.plan.project.name) — pominięto po wcześniejszym błędzie"
        }
    }

    /// One line per skill, so a repository that could not be reached names its skills instead of
    /// disappearing into a count.
    static func updateLines(_ result: SkillUpdateResult) -> [String] {
        result.updated.map { "Zaktualizowano \($0.id)" } + result.unchanged.map { "Bez zmian: \($0)" } + result.failed.map { "✗ \($0.id) — \($0.reason)" }
    }

    static func updatePreviewLines(_ plan: SkillUpdatePlan) -> [String] {
        var lines = ["Podgląd aktualizacji — nic nie zapisano. Treść plików może zawierać prywatne dane."]
        for update in plan.updates {
            lines.append("\(update.skill.name) → \(update.revision ?? "wersja lokalna")\(update.mergedLocalChanges ? " (zmiany z biblioteki scalone ze źródłem)" : "")")
            lines.append("Projekty: \(update.usage.projects.joined(separator: ", "))")
            lines += auditFindingLines(update.findings)
            for change in update.changes {
                lines.append("  \(change.kind): \(change.path) \(change.note)")
                if change.oldText != nil || change.newText != nil {
                    lines += TextDiff.lines(old: change.oldText ?? "", new: change.newText ?? "").map { line in
                        (line.kind == .added ? "+ " : line.kind == .removed ? "- " : "  ") + line.text
                    }
                }
            }
        }
        return lines + plan.unchanged.map { "Bez zmian: \($0)" } + plan.failed.map { "✗ \($0.id): \($0.reason)" } + upstreamLines(plan)
    }

    /// What the audit found in a version about to be written, one line per finding.
    static func auditFindingLines(_ findings: [AuditFinding]) -> [String] {
        findings.map { "  \($0.severity == .critical ? "✗" : "!") audyt \($0.skill)/\($0.file):\($0.line) \($0.rule)" }
    }

    /// Skills the source repositories added or dropped since the last import or update.
    static func upstreamLines(_ plan: SkillUpdatePlan) -> [String] {
        plan.newUpstream.map { item in
            "+ nowy w \(item.repository): \(item.path) — dodasz: agentbox add \(item.location)" + (item.path == "." ? "" : " --path \(item.path)") + (item.branch.map { " --branch \($0)" } ?? "")
        } + plan.removedUpstream.map { "- \($0): repozytorium nie ma już tego folderu — usuniesz: agentbox delete \($0)" }
    }

    static func docState(_ preview: GlobalDocPreview) -> String {
        if let added = preview.added.first { return "+\(added)" + (preview.removed.first.map { " (zamiast \($0))" } ?? "") }
        if let removed = preview.removed.first { return "-\(removed)" }
        if preview.updated { return "~\(preview.docID ?? "")" }
        return "bez zmian"
    }

    static func refresh(service: SkillboxService) async throws -> [String] {
        var lines = ["1/4 Sprawdzanie aktualizacji skilli…"]
        let plan = try await service.previewSkillUpdates()
        // Every failed skill is named: one repository that moved its folders fails several at once.
        guard plan.failed.isEmpty else {
            throw PartialFailure(lines: lines + plan.failed.map { "✗ \($0.id) — \($0.reason)" }, errorDescription: "nie udało się sprawdzić \(PolishNoun.skillGenitive(plan.failed.count)) — nic nie zmieniono")
        }
        lines.append("2/4 Pełny backup przed aktualizacją i przyjęcie sprawdzonych wersji…")
        // A version the audit flags is left for `agentbox update <skill>`, where it is looked at.
        lines += plan.blocked.map { "! \($0.id) — pominięto: krytyczne znaleziska audytu (agentbox update \($0.id) --dry-run)" }
        let updated = try await service.applySkillUpdates(plan.updates.filter { !$0.isBlocked })
        try await service.recordUpstream(plan.scans, markingNewAsSeen: true)
        let updates = updated.map(\.id)
        let backupName: String
        if updated.isEmpty { backupName = try await service.createFullBackup(applicationVersion: "CLI").name }
        else {
            guard let backup = try await service.fullBackups().first(where: { $0.problem == nil }) else { throw SkillboxError.commandFailed("Brak pełnego backupu po aktualizacji") }
            backupName = backup.name
        }
        lines += updateLines(SkillUpdateResult(updated: updated, unchanged: plan.unchanged))
        lines += upstreamLines(plan)
        lines.append("Utworzono \(backupName)")
        lines.append("3/4 Synchronizacja projektów…")
        let outcomes = try await service.syncAllProjectsTransactions()
        lines += try await service.projectsWithoutFolder().map { "? \($0.name) — brak folderu, pominięto" }
        lines += outcomes.map(Self.line)
        // Synchronization installs only missing plugins; installed ones are brought up to date here.
        lines.append("4/4 Aktualizacja pluginów Claude…")
        do { lines += try await service.updateClaudePlugins() }
        catch { throw PartialFailure(lines: lines + ["✗ pluginy — \(error.localizedDescription)"], errorDescription: "nie udało się zaktualizować pluginów Claude") }
        return try requireAllSynced(lines + summary(updates: updates, backupName: backupName, outcomes: outcomes), outcomes: outcomes)
    }

    /// A closing block for `refresh`. The per-project lines above scroll away on a long run, and a
    /// rolled-back or skipped project was reported only there — so the run could end looking fine
    /// while a project had actually failed. The summary names those projects explicitly.
    static func summary(updates: [String], backupName: String, outcomes: [ProjectSyncOutcome]) -> [String] {
        let synced = outcomes.filter { $0.state == .synced }
        let upToDate = outcomes.filter { $0.state == .upToDate }
        let failed = outcomes.filter { if case .failed = $0.state { return true } else { return false } }
        let blocked = outcomes.filter { if case .blocked = $0.state { return true } else { return false } }
        let skipped = outcomes.filter { $0.state == .skipped }
        var counts = ["✓ \(synced.count) zsynchronizowano", "= \(upToDate.count) bez zmian"]
        if !blocked.isEmpty { counts.append("✗ \(blocked.count) zablokowano") }
        if !failed.isEmpty { counts.append("✗ \(failed.count) cofnięto") }
        if !skipped.isEmpty { counts.append("– \(skipped.count) pominięto") }
        var lines = [
            String(repeating: "─", count: 52),
            "PODSUMOWANIE",
            "  Skille          \(updates.isEmpty ? "bez aktualizacji" : "zaktualizowano \(updates.count): \(updates.joined(separator: ", "))")",
            "  Backup lokalny  \(backupName)",
            "  Projekty        \(outcomes.count) — \(counts.joined(separator: ", "))"
        ]
        if !failed.isEmpty || !blocked.isEmpty {
            lines.append("  Wymaga uwagi:")
            for outcome in blocked {
                if case .blocked(let reason) = outcome.state { lines.append("    ✗ \(outcome.plan.project.name) — \(reason)") }
            }
            for outcome in failed {
                if case .failed(let reason) = outcome.state { lines.append("    ✗ \(outcome.plan.project.name) — \(reason)") }
            }
            for outcome in skipped { lines.append("    – \(outcome.plan.project.name) — nie próbowano po błędzie") }
        }
        return lines
    }
}
