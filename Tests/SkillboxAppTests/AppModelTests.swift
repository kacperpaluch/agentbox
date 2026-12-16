import XCTest
@testable import AgentboxApp
import SkillboxCore

/// The window's own logic: what an action leaves in `message`, what lands in the operation log,
/// when statuses are recomputed and what the library watcher is allowed to wake up for.
///
/// Every test drives a real service on a temporary library — the same way the core suites work —
/// because the interesting behaviour here is the ordering between an action, the reload that
/// follows it and the published state a view reads.
@MainActor
final class AppModelTests: XCTestCase {
    private var root: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    /// A model on a library of its own. The real one must never be touched by a test.
    private func makeModel() async throws -> AppModel {
        let model = AppModel(root: root.appending(path: "library"), startsAutomatically: false, userHome: root.appending(path: "home"))
        await model.reload()
        XCTAssertNil(model.serviceError)
        return model
    }

    private func makeSkill(_ id: String, content: String = "wersja 1") throws -> URL {
        let folder = root.appending(path: "source/\(id)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "---\nname: \(id)\ndescription: Demo\n---\n\(content)\n".write(to: folder.appending(path: "SKILL.md"), atomically: true, encoding: .utf8)
        return folder
    }

    private func makeProjectFolder(_ name: String) throws -> URL {
        let folder = root.appending(path: name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    func testAssignmentsAndMovingHeaderReloadTheLibraryWithoutLoggingValue() async throws {
        let model = try await makeModel()
        let server = MCPServer(name: "api", transport: .http, url: "https://example.test")
        let field = MCPManagedField(location: .header, key: "Authorization", value: "Bearer dummy-secret", classification: .literal)
        let saved = await model.saveMCPServer(server, fields: [field])
        XCTAssertTrue(saved)
        let original = try XCTUnwrap(model.mcp.servers.first)
        await model.addProject(Project(name: "app", path: try makeProjectFolder("app").path), selection: AttachmentSelection())
        let target = SelectionTarget.project(try XCTUnwrap(model.projects.first).id)
        let item = LibraryItemReference.server(original.id)
        let assigned = await model.saveAssignments(item, from: [], to: [target])
        XCTAssertTrue(assigned)
        XCTAssertEqual(model.assignments(item), [target])
        let invalid = await model.saveAssignments(item, from: [target], to: [.global])
        XCTAssertFalse(invalid)
        XCTAssertEqual(model.assignments(item), [target])
        let moved = await model.moveMCPValue(original, key: field.key, variable: "API_TOKEN")
        XCTAssertTrue(moved)
        XCTAssertEqual(model.mcp.servers.first?.headers[field.key], "API_TOKEN")
        XCTAssertNil(model.mcp.servers.first?.literalHeaders)
        let file = SkillboxService.mcpEnvironmentFile(home: model.userHome)
        XCTAssertTrue(try String(contentsOf: file, encoding: .utf8).contains("export API_TOKEN='dummy-secret'"))
        let stale = await model.moveMCPValue(original, key: field.key, variable: "OTHER")
        XCTAssertFalse(stale)
        XCTAssertFalse(model.operationLog.contains { $0.text.contains("dummy-secret") })
    }

    // MARK: Trash

    /// A deleted skill is listed in the trash and restoring it puts it back in the list the views
    /// read, with the trash emptied — the reload after each action is what the view relies on.
    func testDeletedSkillCanBeRestoredFromTheTrash() async throws {
        let model = try await makeModel()
        await model.addLocal(try makeSkill("notes"))
        await model.deleteSkills(["notes"])
        XCTAssertTrue(model.skills.isEmpty)
        await model.loadTrash()
        XCTAssertEqual(model.trashedSkills.map(\.skill.id), ["notes"])

        await model.restoreTrashed(model.trashedSkills[0])
        XCTAssertEqual(model.skills.map(\.id), ["notes"])
        XCTAssertTrue(model.trashedSkills.isEmpty)
        XCTAssertTrue(model.message.contains("Przywrócono skill notes"), model.message)
    }

    // MARK: Export and import

    /// The import sheet sends only what is ticked; a ticked item the library has is replaced, and
    /// the window shows the new state as soon as the sheet closes. A failed export leaves the sheet
    /// open with the reason.
    func testImportReplacesTickedItemsAndReloads() async throws {
        let model = try await makeModel()
        await model.addLocal(try makeSkill("notes", content: "z eksportu"))
        await model.addLocal(try makeSkill("inny"))
        let file = root.appending(path: "eksport.zip")
        let exported = await model.exportLibrary(LibraryTransferSelection(skills: ["notes", "inny"]), to: file)
        XCTAssertTrue(exported)
        let failed = await model.exportLibrary(LibraryTransferSelection(skills: ["brak"]), to: root.appending(path: "x.zip"))
        XCTAssertFalse(failed)

        let other = AppModel(root: root.appending(path: "druga"), startsAutomatically: false, userHome: root.appending(path: "home"))
        await other.reload()
        await other.addLocal(try makeSkill("notes", content: "lokalna"))
        let inspected = await other.inspectLibraryExport(file)
        let contents = try XCTUnwrap(inspected)
        XCTAssertEqual(contents.items.filter(\.exists).map(\.name), ["notes"])
        let imported = await other.importLibrary(from: file, selection: LibraryTransferSelection(skills: ["notes"]))
        XCTAssertTrue(imported)
        XCTAssertEqual(other.skills.map(\.id), ["notes"], "nie zaznaczony skill nie wchodzi")
        let text = try await other.service!.skillMarkdown(skillID: "notes")
        XCTAssertTrue(text.contains("z eksportu"))
        XCTAssertTrue(other.message.contains("zastąpiono 1 element"))
    }

    // MARK: Skill text

    /// The editor copies `markdown` into its draft, so the text must say which skill it belongs to,
    /// and a file that cannot be read must leave nothing to edit rather than an empty text that
    /// saving would write over it.
    func testSkillTextBelongsToTheSkillItWasReadFor() async throws {
        let model = try await makeModel()
        await model.addLocal(try makeSkill("alfa", content: "tekst alfa"))
        await model.addLocal(try makeSkill("beta", content: "tekst beta"))

        model.selection = "beta"
        await model.loadMarkdown()
        XCTAssertEqual(model.markdownSkillID, "beta")
        XCTAssertTrue(model.markdown.contains("tekst beta"))

        try Data([0xFF, 0xFE, 0x00]).write(to: root.appending(path: "library/skills/alfa/SKILL.md"))
        model.selection = "alfa"
        await model.loadMarkdown()
        XCTAssertNil(model.markdownSkillID, "nieczytelny SKILL.md nie może trafić do edytora jako pusty tekst")
        XCTAssertEqual(model.operationLog.first?.kind, .error)
    }

    // MARK: Reload

    func testReloadPublishesEverythingAViewReads() async throws {
        let model = try await makeModel()
        await model.addLocal(try makeSkill("demo"))
        let folder = try makeProjectFolder("app")
        await model.addProject(Project(name: "app", path: folder.path), selection: AttachmentSelection(tools: [.claude], skillIDs: ["demo"]))

        XCTAssertEqual(model.skills.map(\.id), ["demo"])
        XCTAssertEqual(model.projects.map(\.name), ["app"])
        XCTAssertEqual(model.storedProjects.map(\.name), ["app"])
        // A project that has never been synchronized is not "aktualny", and the badge reads that
        // dictionary directly.
        let status = try XCTUnwrap(model.statuses[try XCTUnwrap(model.projects.first).id])
        XCTAssertNotEqual(status.state, .synced)
    }

    /// Every action ends with a reload, and the statuses have to come with it. Without that the
    /// badge kept saying `Aktualny` until the user happened to press `Sprawdź stan`.
    func testStatusIsRecomputedAfterEveryAction() async throws {
        let model = try await makeModel()
        await model.addLocal(try makeSkill("demo"))
        let folder = try makeProjectFolder("app")
        await model.addProject(Project(name: "app", path: folder.path), selection: AttachmentSelection(tools: [.claude], skillIDs: ["demo"]))
        let project = try XCTUnwrap(model.projects.first)

        await model.syncEverything(project)
        XCTAssertEqual(model.statuses[project.id]?.state, .synced)

        // Editing the skill through the app must flip the badge without any further user action.
        _ = await model.saveSkillMarkdown("demo", content: "---\nname: demo\ndescription: Demo\n---\nwersja 2\n")
        XCTAssertNotEqual(model.statuses[project.id]?.state, .synced)

        await model.syncEverything(project)
        XCTAssertEqual(model.statuses[project.id]?.state, .synced)
    }

    // MARK: Messages and the operation log

    func testFailedActionReportsTheReasonAndKeepsItInTheLog() async throws {
        let model = try await makeModel()
        let folder = try makeProjectFolder("app")
        await model.addProject(Project(name: "app", path: folder.path), selection: AttachmentSelection(tools: [.claude]))
        // A second project with the same name is refused by the service.
        await model.addProject(Project(name: "app", path: try makeProjectFolder("other").path), selection: AttachmentSelection(tools: [.claude]))

        XCTAssertTrue(model.message.contains("app"), "komunikat musi nazwać powód: \(model.message)")
        XCTAssertEqual(model.operationLog.first?.kind, .error)
        XCTAssertEqual(model.projects.count, 1, "nieudana akcja nie może zostawić projektu w bibliotece")
    }

    func testSuccessfulActionIsRecordedAsSuccess() async throws {
        let model = try await makeModel()
        await model.addLocal(try makeSkill("demo"))

        // The automatic daily backup logs itself too, so the entry is looked up rather than
        // assumed to be first.
        let entry = model.operationLog.first { $0.text.contains("Dodano skill") }
        XCTAssertEqual(entry?.kind, .success)
    }

    /// `Synchronizuj wszystko` reports three different outcomes and the wording is what tells the
    /// user whether anything actually happened.
    func testSyncAllDistinguishesWrittenProjectsFromUnchangedOnes() async throws {
        let model = try await makeModel()
        await model.addLocal(try makeSkill("demo"))
        for name in ["one", "two"] {
            let folder = try makeProjectFolder(name)
            await model.addProject(Project(name: name, path: folder.path), selection: AttachmentSelection(tools: [.claude], skillIDs: ["demo"]))
        }

        let firstRun = await model.syncAllProjects()
        let first = try XCTUnwrap(firstRun)
        XCTAssertEqual(first.filter { $0.state == .synced }.count, 2)
        XCTAssertTrue(model.message.contains("2"), "pierwszy przebieg zapisuje oba projekty: \(model.message)")

        let secondRun = await model.syncAllProjects()
        let second = try XCTUnwrap(secondRun)
        XCTAssertEqual(second.filter { $0.state == .upToDate }.count, 2)
        XCTAssertTrue(model.message.contains("bez zmian"), "drugi przebieg nie ma nic do zapisania: \(model.message)")
    }

    /// One unreachable repository must not swallow the skills that did update — the message is the
    /// only place the user learns which half succeeded.
    func testUpdateAllReportsFailedSkillsAlongsideUpdatedOnes() async throws {
        let model = try await makeModel()
        await model.addLocal(try makeSkill("keeper"))
        let repo = try makeProjectFolder("gone")
        try "---\nname: gone\ndescription: Demo\n---\n".write(to: repo.appending(path: "SKILL.md"), atomically: true, encoding: .utf8)
        try runGit(["init"], in: repo)
        try runGit(["-c", "user.name=Test", "-c", "user.email=test@example.com", "add", "."], in: repo)
        try runGit(["-c", "user.name=Test", "-c", "user.email=test@example.com", "commit", "-m", "init"], in: repo)
        await model.addGit(repo.absoluteURL.absoluteString, subpath: "")
        XCTAssertEqual(model.skills.count, 2, "przygotowanie: dwa skille w bibliotece")
        try FileManager.default.removeItem(at: repo)
        _ = try makeSkill("keeper", content: "wersja 2")
        model.updateAvailable = ["keeper", "gone"]

        await model.updateAllAvailable()

        XCTAssertTrue(model.message.contains("Nie udało się"), "komunikat musi wymienić nieudane: \(model.message)")
        XCTAssertTrue(model.message.contains("gone"))
        let plan = try XCTUnwrap(model.updateReview)
        XCTAssertEqual(plan.updates.map(\.id), ["keeper"], "\(plan.failed)")
        XCTAssertFalse(model.markdown.contains("wersja 2"), "podgląd jeszcze nie zapisuje")
        let accepted = await model.acceptSkillUpdates(plan, selected: ["keeper"], synchronizing: false)
        XCTAssertTrue(accepted)
        XCTAssertFalse(model.updateAvailable.contains("keeper"), "zaktualizowany skill znika z listy dostępnych")
        XCTAssertTrue(model.updateAvailable.contains("gone"), "nieudany skill zostaje do ponowienia")
        XCTAssertEqual(model.operationLog.filter { $0.text.hasPrefix("Zaktualizowano") }.count, 1, "jedno zdarzenie to jeden wpis w historii")
    }

    func testDeletingAProjectWithItsFilesSaysHowMuchWasRemoved() async throws {
        let model = try await makeModel()
        await model.addLocal(try makeSkill("demo"))
        let folder = try makeProjectFolder("app")
        await model.addProject(Project(name: "app", path: folder.path), selection: AttachmentSelection(tools: [.claude], skillIDs: ["demo"]))
        let project = try XCTUnwrap(model.projects.first)
        await model.syncEverything(project)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appending(path: ".claude/skills/demo/SKILL.md").path))

        await model.deleteProject(project, removingFiles: true)

        XCTAssertTrue(model.projects.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appending(path: ".claude/skills/demo").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.path), "folder projektu zostaje na dysku")
    }

    func testDeletingMissingProjectsRemovesOnlyProjectsWhoseFolderIsGone() async throws {
        let model = try await makeModel()
        let kept = try makeProjectFolder("kept"), gone = try makeProjectFolder("gone")
        await model.addProject(Project(name: "kept", path: kept.path), selection: AttachmentSelection(tools: [.claude]))
        await model.addProject(Project(name: "gone", path: gone.path), selection: AttachmentSelection(tools: [.claude]))
        try FileManager.default.removeItem(at: gone)
        await model.loadStatuses()
        XCTAssertEqual(model.missingProjects.map(\.name), ["gone"])

        await model.deleteMissingProjects()

        XCTAssertEqual(model.projects.map(\.name), ["kept"])
        XCTAssertTrue(model.missingProjects.isEmpty)
    }

    func testProjectFilterPutsProblemsFirstAndMatchesNameOrPath() {
        let blocked = Project(name: "zeta", path: "/tmp/zeta"), missing = Project(name: "beta", path: "/tmp/beta")
        let pending = Project(name: "alpha", path: "/tmp/alpha"), synced = Project(name: "aaa", path: "/work/aaa")
        let statuses: [UUID: ProjectStatus] = [
            blocked.id: ProjectStatus(projectID: blocked.id, state: .blocked("x")),
            missing.id: ProjectStatus(projectID: missing.id, state: .missing),
            pending.id: ProjectStatus(projectID: pending.id, state: .pending(added: 1, outdated: 0, removed: 0)),
            synced.id: ProjectStatus(projectID: synced.id, state: .synced),
        ]
        XCTAssertEqual(ProjectFilter.sorted([synced, pending, missing, blocked], statuses: statuses).map(\.name), ["zeta", "beta", "alpha", "aaa"])
        XCTAssertEqual([blocked, missing, pending, synced].filter { ProjectFilter.problems.includes(statuses[$0.id]?.state) }.map(\.name), ["zeta", "beta"])
        XCTAssertEqual([blocked, missing, pending, synced].filter { ProjectFilter.pending.includes(statuses[$0.id]?.state) }.map(\.name), ["alpha"])
        XCTAssertTrue(ProjectFilter.matches(synced, search: "work"), "szukanie obejmuje ścieżkę")
        XCTAssertFalse(ProjectFilter.matches(synced, search: "zeta"))
    }

    func testDeletingCheckedProjectsRemovesThemInOneAction() async throws {
        let model = try await makeModel()
        for name in ["one", "two", "three"] {
            await model.addProject(Project(name: name, path: try makeProjectFolder(name).path), selection: AttachmentSelection(tools: [.claude]))
        }
        let chosen = model.projects.filter { $0.name != "two" }

        await model.deleteProjects(chosen, removingFiles: false)

        XCTAssertEqual(model.projects.map(\.name), ["two"])
        XCTAssertEqual(model.operationLog.first?.text, "Usunięto z Agentbox: 2 projekty; pliki w ich folderach zostały bez zmian")
    }

    func testSkillPreviewSplitsFrontMatterHeadingsCodeAndParagraphs() {
        let text = "---\nname: demo\ndescription: >\n  Robi coś\n  przydatnego\nlicense: MIT\n---\n# Tytuł\n\nPierwszy **akapit**\n- punkt\n\n```\nkod # nie nagłówek\n```\n"
        let document = SkillMarkdown.parse(text)
        XCTAssertEqual(document.field("description"), "Robi coś przydatnego")
        XCTAssertEqual(document.field("license"), "MIT")
        XCTAssertEqual(document.blocks, [.heading(level: 1, text: "Tytuł"), .paragraph("Pierwszy **akapit**\n- punkt"), .code("kod # nie nagłówek")])
        XCTAssertEqual(SkillMarkdown.parse("# Bez nagłówka YAML").blocks, [.heading(level: 1, text: "Bez nagłówka YAML")])
    }

    func testServerSummaryNeverShowsArgumentValuesOrURLPaths() {
        let local = MCPServer(name: "x", transport: .stdio, command: "/usr/local/bin/npx", arguments: ["-y", "--api-key=dummy-secret", "@scope/server", "dummy-secret-token"])
        XCTAssertEqual(local.launchSummary, "npx @scope/server")
        let remote = MCPServer(name: "y", transport: .http, url: "https://api.example.com/mcp?token=dummy-secret")
        XCTAssertEqual(remote.launchSummary, "api.example.com")
    }

    // MARK: Adoption from a project

    /// Both halves of "przejmij z projektu" — a skill the library never knew and a change made to
    /// one it did — are one user decision, so they are one action with one message.
    func testAdoptingNewSkillsAndChangesIsOneAction() async throws {
        let model = try await makeModel()
        await model.setEnabledTools([.claude])
        await model.addLocal(try makeSkill("znany"))
        let folder = try makeProjectFolder("app")
        await model.addProject(Project(name: "app", path: folder.path), selection: AttachmentSelection(tools: [.claude], skillIDs: ["znany"]))
        let project = try XCTUnwrap(model.projects.first)
        await model.syncEverything(project)

        // One managed skill improved in the project, one written there by hand.
        try "---\nname: znany\ndescription: Demo\n---\npoprawka z projektu\n"
            .write(to: folder.appending(path: ".claude/skills/znany/SKILL.md"), atomically: true, encoding: .utf8)
        let handwritten = folder.appending(path: ".claude/skills/reczny")
        try FileManager.default.createDirectory(at: handwritten, withIntermediateDirectories: true)
        try "---\nname: reczny\ndescription: Demo\n---\n".write(to: handwritten.appending(path: "SKILL.md"), atomically: true, encoding: .utf8)

        let changes = try await model.driftedSkills(project)
        XCTAssertEqual(changes.map(\.skillID), ["znany"])
        let newOnes = try await model.adoptableSkills(project)
        XCTAssertEqual(newOnes.map(\.suggestedID), ["reczny"])

        await model.adoptFromProject(newSkills: newOnes, changes: changes)

        XCTAssertEqual(model.skills.map(\.id).sorted(), ["reczny", "znany"])
        let library = try await XCTUnwrap(model.service).skillMarkdown(skillID: "znany")
        XCTAssertTrue(library.contains("poprawka z projektu"))
        XCTAssertEqual(model.statuses[project.id]?.state, .synced, "projekt oddał zmianę, więc nie ma już rozjazdu")
        XCTAssertEqual(model.operationLog.first?.kind, .success)
    }

    // MARK: Usage

    func testUsageAnswersWhereALibraryItemLands() async throws {
        let model = try await makeModel()
        await model.addLocal(try makeSkill("wspolny"))
        for name in ["one", "two"] {
            let folder = try makeProjectFolder(name)
            await model.addProject(Project(name: name, path: folder.path), selection: AttachmentSelection(tools: [.claude], skillIDs: ["wspolny"]))
        }

        let usage = await model.usage(ofSkill: "wspolny")

        XCTAssertEqual(usage.projects, ["one", "two"])
        XCTAssertEqual(usage.summary, "2 projekty")
    }

    // MARK: Niezapisany wybór w inspektorze

    /// The form is a view on the model: another tab or project shows the same unsaved boxes, and a
    /// choice changed elsewhere meanwhile keeps what this edit does not name.
    func testUnsavedChoiceSurvivesAndSavesOnlyTheChange() async throws {
        let model = try await makeModel()
        for id in ["pierwszy", "drugi", "trzeci"] { await model.addLocal(try makeSkill(id)) }
        let folder = try makeProjectFolder("app")
        await model.addProject(Project(name: "app", path: folder.path), selection: AttachmentSelection(skillIDs: ["pierwszy"]))
        let project = try XCTUnwrap(model.projects.first)
        let target = SelectionTarget.project(project.id)

        var edited = model.draftSelection(for: target)
        edited.skillIDs.append("drugi")
        model.edit(target, to: edited)
        model.editGitignore(project.id, to: true)
        XCTAssertTrue(model.isDirty(target))
        XCTAssertFalse(model.isDirty(.global))

        // The CLI changes the same project while the form is open.
        let service = try XCTUnwrap(model.service)
        _ = try await AgentboxCommand.run(["project", "set", "app", "--add-skills", "trzeci", "--remove-skills", "pierwszy"], service: service)
        await model.reload()
        XCTAssertEqual(Set(model.draftSelection(for: target).skillIDs), ["drugi", "trzeci"], "formularz pokazuje obie zmiany")

        let renamed = await model.renameProject({ var value = project; value.name = "nowa"; return value }())
        XCTAssertTrue(renamed)
        XCTAssertTrue(model.isDirty(target), "zmiana nazwy nie rusza szkicu")

        let saved = await model.saveDraft(target, named: "app")
        XCTAssertTrue(saved)
        XCTAssertFalse(model.isDirty(target))
        XCTAssertEqual(model.selection(for: target).skillIDs, ["drugi", "trzeci"])
        let stored = try XCTUnwrap(model.storedProject(id: project.id))
        XCTAssertEqual(stored.name, "nowa")
        XCTAssertEqual(stored.manageGitignore, true)
    }

    func testTickingBackLeavesNothingToSaveAndGoneItemsAreDropped() async throws {
        let model = try await makeModel()
        await model.addLocal(try makeSkill("demo"))
        let folder = try makeProjectFolder("app")
        await model.addProject(Project(name: "app", path: folder.path), selection: AttachmentSelection())
        let id = try XCTUnwrap(model.projects.first).id, target = SelectionTarget.project(id)
        model.edit(target, to: AttachmentSelection(skillIDs: ["demo"]))
        model.edit(target, to: AttachmentSelection())
        model.editGitignore(id, to: true); model.editGitignore(id, to: false)
        XCTAssertFalse(model.isDirty(target))

        model.edit(target, to: AttachmentSelection(skillIDs: ["demo"]))
        await model.deleteSkill("demo")
        XCTAssertFalse(model.isDirty(target), "usuniętego skilla nie ma już jak odznaczyć ani zapisać")
        model.editGitignore(id, to: true)
        let project = try XCTUnwrap(model.projects.first)
        await model.deleteProject(project, removingFiles: false)
        XCTAssertFalse(model.isDirty(target))
    }

    func testGlobalDraftIsSavedAndDiscarded() async throws {
        let model = try await makeModel()
        await model.addLocal(try makeSkill("demo"))
        model.edit(.global, to: AttachmentSelection(skillIDs: ["demo"]))
        model.discardDraft(.global)
        XCTAssertTrue(model.draftSelection(for: .global).skillIDs.isEmpty)
        model.edit(.global, to: AttachmentSelection(skillIDs: ["demo"]))
        let saved = await model.saveDraft(.global, named: "Ten Mac")
        XCTAssertTrue(saved)
        XCTAssertEqual(model.global.skillIDs, ["demo"])
    }

    /// A run with a blocked project wrote the others; the reason still has to be an error in history.
    func testBlockedProjectIsReportedAndCleaningFailureIsAnError() async throws {
        let model = try await makeModel()
        await model.addLocal(try makeSkill("demo"))
        for name in ["a", "b"] {
            let folder = try makeProjectFolder(name)
            await model.addProject(Project(name: name, path: folder.path), selection: AttachmentSelection(skillIDs: ["demo"]))
        }
        _ = await model.syncAllProjects()
        let path = try XCTUnwrap(model.projects.first { $0.name == "a" }).path
        try "moje".write(to: URL(fileURLWithPath: path).appending(path: ".agents/skills/demo/SKILL.md"), atomically: true, encoding: .utf8)
        let run = await model.syncAllProjects()
        let outcomes = try XCTUnwrap(run)
        XCTAssertEqual(outcomes.count, 2)
        XCTAssertEqual(outcomes.last?.state, .upToDate)
        XCTAssertTrue(model.operationLog.contains { $0.kind == .error && $0.text.hasPrefix("a: ") })
        let cleaned = await model.setEnabledTools([.claude], cleaning: true)
        XCTAssertFalse(cleaned)
        XCTAssertEqual(model.operationLog.first?.kind, .error)
        XCTAssertEqual(model.enabledTools, [.claude])
        let project = try XCTUnwrap(model.projects.first { $0.name == "a" })
        let overwritten = await model.syncEverything(project, overwritingEdits: true)
        XCTAssertTrue(overwritten)
    }

    func testNamedBackupFromTheWindow() async throws {
        let model = try await makeModel()
        let created = await model.createFullBackup(named: "przed zmianą")
        XCTAssertTrue(created)
        XCTAssertEqual(model.fullBackups.first?.label, "przed zmianą")
        let refused = await model.createFullBackup(named: "a/b")
        XCTAssertFalse(refused)
        XCTAssertEqual(model.operationLog.first?.kind, .error)
    }

    // MARK: Błędy nie mogą wyglądać jak sukces

    /// A damaged library makes every one of these fail. None of them may answer the way success
    /// does: an empty list closed the sync sheet, `Void` let the global sheet sync the old choice,
    /// and a failed lookup said "unused" right in the delete confirmation.
    func testFailuresAreNotReportedInTheShapeOfSuccess() async throws {
        let model = try await makeModel()
        await model.addLocal(try makeSkill("demo"))
        let folder = try makeProjectFolder("app")
        await model.addProject(Project(name: "app", path: folder.path), selection: AttachmentSelection(tools: [.claude], skillIDs: ["demo"]))
        try "{ zepsuty".write(to: root.appending(path: "library/selections.json"), atomically: true, encoding: .utf8)

        let outcomes = await model.syncAllProjects()
        XCTAssertNil(outcomes, "przebieg, który się nie zaczął, nie jest pustym sukcesem")
        model.edit(.global, to: AttachmentSelection(skillIDs: ["demo"]))
        let savedSelection = await model.saveDraft(.global, named: "test")
        XCTAssertFalse(savedSelection)
        XCTAssertTrue(model.isDirty(.global), "nieudany zapis nie gubi zaznaczeń")
        let usage = await model.usage(ofSkill: "demo")
        XCTAssertFalse(usage.isUnused)
        XCTAssertNotNil(usage.failure)
        XCTAssertNotNil(usage.summary)
    }

    func testMissingMCPFieldsAreAnErrorNotAnEmptyForm() async throws {
        let model = try await makeModel()
        do {
            _ = try await model.managedFields(for: MCPServer(name: "nieistniejacy", transport: .stdio, command: "npx"))
            XCTFail("oczekiwano błędu")
        } catch {}
    }

    /// A failed update used to be swallowed into a green "Zaktualizowano 0 skilli" in the operation
    /// log. An error has to look like an error.
    func testFailedUpdateIsReportedAsAnErrorNotAsZeroUpdates() async throws {
        let model = try await makeModel()
        // An id nothing in the library knows: `updateSkills` throws rather than returning a result.
        model.updateAvailable = ["nie-ma-takiego"]

        await model.updateAllAvailable()

        XCTAssertEqual(model.operationLog.first?.kind, .error, "komunikat: \(model.message)")
        XCTAssertFalse(model.message.contains("Zaktualizowano 0"), "błąd nie może być zapisany jako udana aktualizacja: \(model.message)")
    }

    /// A form reports whether the save went through, so the sheet can stay open with everything the
    /// user typed still in it.
    func testSavingAProjectReportsFailureInsteadOfLosingTheForm() async throws {
        let model = try await makeModel()
        let folder = try makeProjectFolder("app")
        await model.addProject(Project(name: "app", path: folder.path), selection: AttachmentSelection(tools: [.claude]))

        let accepted = await model.addProject(Project(name: "app", path: try makeProjectFolder("inny").path), selection: AttachmentSelection(tools: [.claude]))

        XCTAssertFalse(accepted, "duplikat nazwy musi zwrócić porażkę, żeby arkusz został otwarty")
        XCTAssertEqual(model.projects.count, 1)
        let created = await model.createSkill(NewSkillDraft(id: "nowy", name: "nowy", description: "", content: "treść", tags: []))
        XCTAssertTrue(created, "poprawny zapis nadal zwraca sukces")
    }

    func testNewSkillShowsItsScriptsAndAFailedAddKeepsTheList() async throws {
        let model = try await makeModel()
        let script = root.appending(path: "run.sh")
        try "echo".write(to: script, atomically: true, encoding: .utf8)

        let created = await model.createSkill(NewSkillDraft(id: "ze-skryptem", content: "treść", attachments: [script]))
        XCTAssertTrue(created)
        XCTAssertEqual(model.skillFiles.map(\.path), ["run.sh"])

        let repeated = await model.addSkillFiles("ze-skryptem", files: [script])
        XCTAssertFalse(repeated, "istniejąca nazwa bez zgody na zastąpienie to porażka, nie cichy sukces")
        let replaced = await model.addSkillFiles("ze-skryptem", files: [script], replacing: true)
        XCTAssertTrue(replaced)
        XCTAssertEqual(model.skillFiles.map(\.path), ["run.sh"])
    }
    // MARK: Inspector

    /// The bulk edit adds what was ticked to every selected project, keeps what each of them had of
    /// its own, and leaves the others alone.
    func testBulkEditReachesEverySelectedProjectOnly() async throws {
        let model = try await makeModel()
        await model.setEnabledTools([.claude])
        for id in ["alfa", "beta", "gamma"] { await model.addLocal(try makeSkill(id)) }
        for (name, own) in [("a", ["alfa"]), ("b", ["beta"]), ("c", [])] {
            await model.addProject(Project(name: name, path: try makeProjectFolder(name).path), selection: AttachmentSelection(tools: [.claude], skillIDs: own))
        }
        let chosen = model.projects.filter { $0.name != "c" }
        let start = model.bulkEditStart(for: chosen)
        XCTAssertTrue(start.skillIDs.isEmpty, "a i b nie mają wspólnych skilli")
        var edited = start
        edited.skillIDs = ["gamma"]
        let saved = await model.saveBulkEdit(from: start, to: edited, manageGitignore: nil, for: chosen)
        XCTAssertTrue(saved)

        for (name, own) in [("a", "alfa"), ("b", "beta")] {
            let preview = try await model.previewProjectSync(try XCTUnwrap(model.projects.first { $0.name == name }))
            XCTAssertEqual(Set(preview.skills.flatMap(\.added)), [own, "gamma"], "\(name) zachowuje własny skill")
        }
        let untouched = try await model.previewProjectSync(try XCTUnwrap(model.projects.first { $0.name == "c" }))
        XCTAssertTrue(untouched.skills.flatMap(\.added).isEmpty, "niezaznaczony projekt zostaje bez zmian")
    }

    /// The `.gitignore` box of `Dodaj wiele` reaches every project the folder adds.
    func testAddingABatchKeepsTheGitignoreChoice() async throws {
        let model = try await makeModel()
        let folder = try makeProjectFolder("paczka")
        for name in ["a", "b"] { try FileManager.default.createDirectory(at: folder.appending(path: name), withIntermediateDirectories: true) }
        let request = BatchProjectRequest(root: ProjectRoot(name: "paczka", path: folder.path), folders: ["a", "b"].map { folder.appending(path: $0).path }, selection: AttachmentSelection(), manageGitignore: true)
        let saved = await model.addBatch(request)
        XCTAssertTrue(saved)
        XCTAssertEqual(model.storedProjects.count, 2)
        XCTAssertTrue(model.storedProjects.allSatisfy { $0.manageGitignore == true })
    }


    // MARK: Inspector

    func testTheMacRowReadsLikeAProjectStatus() {
        XCTAssertNil(AppModel.globalState([]), "bez narzędzi i bez śladów Agentbox nie ma czego pokazać")
        let quiet = SkillSyncPreview(tool: .claude, target: "/h/.claude/skills", added: [], updated: [], removed: [])
        XCTAssertEqual(AppModel.globalState([quiet]), .synced)
        let busy = SkillSyncPreview(tool: .codex, target: "/h/.codex/skills", added: ["a", "b"], updated: ["c"], removed: ["d"])
        XCTAssertEqual(AppModel.globalState([quiet, busy]), .pending(added: 2, outdated: 1, removed: 1))
    }

    /// The document counts once per client file it adds, rewrites or removes; a file already in
    /// place counts as nothing.
    func testTheMacRowCountsTheDocumentPerClient() {
        let same = GlobalDocPreview(tool: .claude, file: "/h/.claude/CLAUDE.md", docID: "z", added: [], removed: [], changed: false)
        XCTAssertEqual(AppModel.globalState([], docs: [same]), .synced)
        let fresh = GlobalDocPreview(tool: .codex, file: "/h/.codex/AGENTS.md", docID: "z", added: ["z"], removed: [], changed: true)
        let edited = GlobalDocPreview(tool: .vibe, file: "/h/.vibe/AGENTS.md", docID: "z", added: [], removed: [], changed: true)
        let gone = GlobalDocPreview(tool: .opencode, file: "/h/.config/opencode/AGENTS.md", docID: nil, added: [], removed: ["z"], changed: true)
        XCTAssertEqual(AppModel.globalState([], docs: [same, fresh, edited, gone]), .pending(added: 1, outdated: 1, removed: 1))
    }
    /// Each client file the Mac's hooks reach counts like a document file; once written, nothing.
    func testTheMacRowCountsHooksPerClientFile() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let home = root.appending(path: "home")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let service = try SkillboxService(root: root.appending(path: "data"))
        let hook = try await service.saveHook(HookDefinition(name: "done", event: "Stop", command: "say done"))
        try await service.assign(.hook(hook.id), adding: [.global], removing: [])
        let pending = try await service.previewGlobalHooks(home: home)
        XCTAssertEqual(AppModel.globalState([], hooks: pending), .pending(added: 2, outdated: 0, removed: 0))
        try await service.syncGlobalSelection(home: home)
        let written = try await service.previewGlobalHooks(home: home)
        XCTAssertEqual(AppModel.globalState([], hooks: written), .synced)
    }
    func testAddingABatchWithAMissingFolderReportsFailureThenSuccess() async throws {
        let model = try await makeModel()
        let selection = AttachmentSelection(tools: [.claude])
        let missing = ProjectRoot(name: "grupa", path: root.appending(path: "missing").path)
        let failed = await model.addBatch(BatchProjectRequest(root: missing, folders: [], selection: selection))
        XCTAssertFalse(failed)
        XCTAssertEqual(model.operationLog.first?.kind, .error)
        XCTAssertTrue(model.projectRoots.isEmpty)
        let folder = try makeProjectFolder("grupa")
        try FileManager.default.createDirectory(at: folder.appending(path: "a"), withIntermediateDirectories: true)
        let saved = await model.addBatch(BatchProjectRequest(root: ProjectRoot(name: "grupa", path: folder.path), folders: [folder.appending(path: "a").path], selection: selection))
        XCTAssertTrue(saved)
        XCTAssertEqual(model.projectRoots.count, 1)
    }


    // MARK: Library watcher

    func testWatcherIgnoresAgentboxOwnBackupDirectories() {
        let library = URL(fileURLWithPath: "/tmp/library")
        XCTAssertFalse(LibraryWatcher.shouldReload(paths: ["/tmp/library/.agentbox-snapshots/2026-01-01"], root: library))
        XCTAssertFalse(LibraryWatcher.shouldReload(paths: ["/tmp/library/backups/full/x"], root: library))
        XCTAssertTrue(LibraryWatcher.shouldReload(paths: ["/tmp/library/catalog.json"], root: library))
        XCTAssertTrue(LibraryWatcher.shouldReload(paths: ["/tmp/library/skills/demo/SKILL.md"], root: library))
        // A burst that carries one real change among our own noise is still a real change.
        XCTAssertTrue(LibraryWatcher.shouldReload(paths: ["/tmp/library/backups/full/x", "/tmp/library/mcp.json"], root: library))
        // Names that merely start the same way are not the directories themselves.
        XCTAssertTrue(LibraryWatcher.shouldReload(paths: ["/tmp/library/backups-notes.md"], root: library))
    }

    /// While Agentbox is writing, the events are its own and that path reloads by itself when it
    /// finishes. Answering them here would only repeat the work mid-action.
    func testWatcherStaysQuietWhileTheAppIsWriting() async throws {
        let model = try await makeModel()

        model.isWorking = true

        XCTAssertFalse(model.libraryChangedOnDisk(), "w trakcie własnego zapisu zdarzenia są nasze")
    }

    func testAutomaticBackupFailureIsVisibleWithoutReplacingToastAndRetryClearsStatus() async throws {
        let model = try await makeModel()
        let now = Date.now
        model.message = "Trwa praca"
        await model.createFullBackupIfDue(now: now, enabled: true)
        let original = try XCTUnwrap(model.fullBackups.first)
        XCTAssertEqual(model.message, "Trwa praca")
        XCTAssertNil(model.automaticBackupError)
        XCTAssertTrue(model.operationLog.contains { $0.kind == .success && $0.text.contains("Automatyczny pełny backup") })

        let docs = root.appending(path: "library/docs.json")
        try Data("not JSON".utf8).write(to: docs)
        let nextDay = now.addingTimeInterval(90000)
        await model.createFullBackupIfDue(now: nextDay, enabled: true)
        XCTAssertNotNil(model.automaticBackupError)
        XCTAssertEqual(model.fullBackups.first?.name, original.name, "ostatnia udana kopia pozostaje widoczna")
        XCTAssertEqual(model.operationLog.first?.kind, .error)
        XCTAssertEqual(model.message, "Trwa praca", "błąd automatyzacji nie pokazuje toastu")
        let count = model.operationLog.count
        await model.createFullBackupIfDue(now: nextDay.addingTimeInterval(1), enabled: true)
        XCTAssertEqual(model.operationLog.count, count, "brak powtarzania błędu przy każdym aktywowaniu okna")
        try FileManager.default.removeItem(at: docs)
        await model.createFullBackupIfDue(now: nextDay.addingTimeInterval(301), enabled: true)
        XCTAssertNil(model.automaticBackupError)
        XCTAssertTrue(model.operationLog.contains { $0.kind == .error && $0.text.contains("Automatyczny backup") })
    }

    func testSkillWrittenIntoTheLibraryFolderIsOfferedAndRegisteredOnRequest() async throws {
        let model = try await makeModel()
        let skills = root.appending(path: "library/skills")
        for (folder, name) in [("raport", "raport"), ("zly", "inna-nazwa")] {
            try FileManager.default.createDirectory(at: skills.appending(path: folder), withIntermediateDirectories: true)
            try "---\nname: \(name)\n---\nTreść\n".write(to: skills.appending(path: "\(folder)/SKILL.md"), atomically: true, encoding: .utf8)
        }

        await model.reload()
        XCTAssertEqual(model.unregisteredSkills.map(\.id), ["raport", "zly"])
        XCTAssertTrue(model.skills.isEmpty, "samo wykrycie niczego nie rejestruje")

        await model.registerUnregisteredSkills()
        XCTAssertEqual(model.skills.map(\.id), ["raport"])
        XCTAssertEqual(model.unregisteredSkills.map(\.id), ["zly"], "folder z problemem zostaje na banerze razem z powodem")
        XCTAssertNotNil(model.unregisteredSkills.first?.problem)
        XCTAssertEqual(model.operationLog.first?.kind, .success)
    }

    func testFailedReviewedUpdateStaysOpenAndKeepsLocalEdit() async throws {
        let model = try await makeModel()
        await model.addLocal(try makeSkill("demo"))
        _ = try makeSkill("demo", content: "wersja 2")
        await model.update("demo")
        let plan = try XCTUnwrap(model.updateReview)
        _ = await model.saveSkillMarkdown("demo", content: "własna poprawka")
        let accepted = await model.acceptSkillUpdates(plan, selected: ["demo"], synchronizing: false)
        XCTAssertFalse(accepted)
        XCTAssertNotNil(model.updateReview, "podgląd zostaje otwarty po błędzie")
        XCTAssertEqual(model.markdown, "własna poprawka")
        XCTAssertEqual(model.operationLog.first?.kind, .error)
    }

    func testRefreshWaitsForAcceptanceAndBacksUpBeforeUpdatingAndSyncing() async throws {
        let model = try await makeModel()
        let repo = try makeSkill("demo", content: "wersja 1")
        try runGit(["init"], in: repo)
        try runGit(["add", "."], in: repo)
        try runGit(["-c", "user.name=Test", "-c", "user.email=test@example.com", "commit", "-m", "initial"], in: repo)
        _ = await model.addGit(repo.absoluteString, subpath: "")
        let folder = try makeProjectFolder("project")
        _ = await model.addProject(Project(name: "project", path: folder.path), selection: AttachmentSelection(tools: [.claude], skillIDs: ["demo"]))
        let project = try XCTUnwrap(model.projects.first)
        await model.syncEverything(project)
        _ = try makeSkill("demo", content: "wersja 2")
        try runGit(["add", "."], in: repo)
        try runGit(["-c", "user.name=Test", "-c", "user.email=test@example.com", "commit", "-m", "update"], in: repo)

        await model.refresh()

        let plan = try XCTUnwrap(model.updateReview)
        XCTAssertTrue(model.reviewIncludesSync)
        let file = folder.appending(path: ".claude/skills/demo/SKILL.md")
        XCTAssertTrue(try String(contentsOf: file, encoding: .utf8).contains("wersja 1"))
        let accepted = await model.acceptSkillUpdates(plan, selected: ["demo"], synchronizing: true)
        XCTAssertTrue(accepted, model.message)
        XCTAssertNil(model.updateReview)
        XCTAssertTrue(try String(contentsOf: file, encoding: .utf8).contains("wersja 2"))
        let backup = try XCTUnwrap(model.fullBackups.first)
        let backedUp = root.appending(path: "library/backups/full/\(backup.name)/skills/demo/SKILL.md")
        XCTAssertTrue(try String(contentsOf: backedUp, encoding: .utf8).contains("wersja 1"))
    }

    // MARK: Helpers

    private func waitUntil(timeout: TimeInterval = 2, _ condition: () -> Bool) async throws {
        let deadline = Date.now.addingTimeInterval(timeout)
        while !condition(), Date.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
    }

    private func runGit(_ arguments: [String], in directory: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
    }

    // MARK: Review of 0.39.2

    /// An action that worked and a reload that then failed are two facts. The success entry keeps
    /// the action's own text, and the reload's error lands in history as an error.
    func testFailedReloadAfterASuccessfulActionIsNotRecordedAsSuccess() async throws {
        let model = try await makeModel()
        await model.addLocal(try makeSkill("demo"))
        try "{ zepsuty".write(to: root.appending(path: "library/selections.json"), atomically: true, encoding: .utf8)

        await model.saveTags("demo", text: "nowy")

        let successes = model.operationLog.filter { $0.kind == .success }.map(\.text)
        XCTAssertEqual(successes.first, "Zapisano tagi", "wpis sukcesu niesie tekst akcji: \(successes)")
        XCTAssertTrue(successes.allSatisfy { ["Zapisano tagi", "Dodano skill z dysku"].contains($0) }, "żaden błąd nie trafia do historii jako sukces: \(successes)")
        XCTAssertTrue(model.operationLog.contains { $0.kind == .error }, "błąd przeładowania jest w historii")
    }

    /// Adding detected subfolders writes nothing into them: synchronizing goes through the preview.
    func testAddingDetectedFoldersDoesNotSynchronizeThem() async throws {
        let model = try await makeModel()
        await model.addLocal(try makeSkill("demo"))
        let parent = try makeProjectFolder("workspace")
        try FileManager.default.createDirectory(at: parent.appending(path: "a"), withIntermediateDirectories: true)
        _ = await model.addBatch(BatchProjectRequest(root: ProjectRoot(name: "grupa", path: parent.path), folders: [parent.appending(path: "a").path], selection: AttachmentSelection(tools: [.claude], skillIDs: ["demo"])))
        let fresh = parent.appending(path: "nowy")
        try FileManager.default.createDirectory(at: fresh, withIntermediateDirectories: true)
        await model.scanRoots()
        XCTAssertEqual(model.detectedFolders.map(\.name), ["nowy"])

        let added = await model.addDetected(model.detectedFolders)

        XCTAssertEqual(added?.map(\.name), ["nowy"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: fresh.appending(path: ".claude").path), "nic nie trafia do projektu bez podglądu")
    }

    /// With the library unavailable there is nothing to copy, so an empty folder must not become a
    /// fresh library reported as the user's own.
    func testMovingAnUnavailableLibraryDoesNotCreateAnEmptyOne() async throws {
        let blocked = root.appending(path: "plik-zamiast-folderu")
        try "x".write(to: blocked, atomically: true, encoding: .utf8)
        let model = AppModel(root: blocked, startsAutomatically: false, userHome: root.appending(path: "home"))
        XCTAssertNotNil(model.serviceError)
        let target = try makeProjectFolder("nowa-biblioteka")

        await model.moveLibrary(to: target)

        XCTAssertNil(model.service)
        XCTAssertEqual(model.rootPath, blocked.path)
        XCTAssertFalse(SkillboxService.isExistingLibrary(at: target), "w wybranym folderze nie powstaje pusta biblioteka")
        XCTAssertEqual(model.operationLog.first?.kind, .error, "błąd zostaje w historii operacji")
    }

    /// SKILLBOX_HOME opens that library in the window, like in the CLI, and a trial run there must
    /// not write into the user's history or touch the shared folder choice.
    func testSkillboxHomeOpensThatLibraryWithoutHistory() async throws {
        let library = root.appending(path: "z-env")
        setenv("SKILLBOX_HOME", library.path, 1)
        defer { unsetenv("SKILLBOX_HOME") }
        let model = AppModel(startsAutomatically: false, userHome: root.appending(path: "home"))
        XCTAssertEqual(model.rootPath, library.path)
        XCTAssertNil(model.historyFile, "historia zostaje w pamięci")
        XCTAssertNotNil(model.service)
        // Picking a folder here would change the saved choice the override hides; refused like the CLI.
        let target = try makeProjectFolder("inna-biblioteka")
        await model.moveLibrary(to: target)
        XCTAssertEqual(model.rootPath, library.path)
        XCTAssertFalse(SkillboxService.isExistingLibrary(at: target))
        XCTAssertEqual(model.operationLog.first?.kind, .error)
    }

    /// The window opened through SKILLBOX_HOME refuses to synchronize Ten Mac, like the CLI. The
    /// model writes into a temporary home, so even a broken guard cannot reach the real one.
    func testSkillboxHomeWindowRefusesToSynchronizeThisMac() async throws {
        let library = root.appending(path: "z-env-mac")
        let home = root.appending(path: "home")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        setenv("SKILLBOX_HOME", library.path, 1)
        defer { unsetenv("SKILLBOX_HOME") }
        let model = AppModel(startsAutomatically: false, userHome: home)
        let synced = await model.syncGlobal()
        XCTAssertFalse(synced)
        XCTAssertTrue(model.message.contains("SKILLBOX_HOME"), model.message)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: home.path), [], "nic nie trafiło do katalogu użytkownika")
    }

    // MARK: Operation history on disk

    /// Yesterday's error is still there after a restart, and the file holding it is 0600 — its
    /// texts can quote configuration.
    func testOperationHistorySurvivesARestartAndIsPrivate() async throws {
        let history = root.appending(path: "historia/operation-log.json")
        let first = AppModel(root: root.appending(path: "library"), startsAutomatically: false, historyFile: history, userHome: root.appending(path: "home"))
        await first.reload()
        await first.saveTags("nie-ma-takiego", text: "x")
        XCTAssertEqual(first.operationLog.first?.kind, .error)

        let attributes = try FileManager.default.attributesOfItem(atPath: history.path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        let second = AppModel(root: root.appending(path: "library"), startsAutomatically: false, historyFile: history, userHome: root.appending(path: "home"))
        XCTAssertEqual(second.operationLog.first?.text, first.operationLog.first?.text, "historia wraca po ponownym uruchomieniu")
    }

    /// A history file that cannot be read is kept aside, not overwritten by the next entry.
    func testDamagedHistoryIsKeptAside() throws {
        let folder = root.appending(path: "historia")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let history = folder.appending(path: "operation-log.json")
        try "{ zepsuty".write(to: history, atomically: true, encoding: .utf8)

        let model = AppModel(root: root.appending(path: "library"), startsAutomatically: false, historyFile: history, userHome: root.appending(path: "home"))

        XCTAssertEqual(model.operationLog.first?.kind, .error)
        let kept = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.contains("damaged") }
        XCTAssertEqual(kept.count, 1, "uszkodzony plik zostaje obok")
    }

    /// The sidebar counts projects that wait for a sync and those with a problem.
    func testProjectAttentionCountsPendingAndProblems() async throws {
        let model = try await makeModel()
        await model.addLocal(try makeSkill("demo"))
        let synced = try makeProjectFolder("aktualny"), pending = try makeProjectFolder("czeka")
        await model.addProject(Project(name: "aktualny", path: synced.path), selection: AttachmentSelection(tools: [.claude], skillIDs: ["demo"]))
        await model.addProject(Project(name: "czeka", path: pending.path), selection: AttachmentSelection(tools: [.claude], skillIDs: ["demo"]))
        let gone = try makeProjectFolder("znika")
        await model.addProject(Project(name: "znika", path: gone.path), selection: AttachmentSelection(tools: [.claude]))
        _ = await model.syncEverything(try XCTUnwrap(model.projects.first { $0.name == "aktualny" }))
        try FileManager.default.removeItem(at: gone)

        await model.loadStatuses()

        XCTAssertEqual(model.projectAttention.pending, 1)
        XCTAssertEqual(model.projectAttention.problems, 1)
    }
}
