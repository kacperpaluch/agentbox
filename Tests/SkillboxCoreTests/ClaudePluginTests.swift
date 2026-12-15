import XCTest
@testable import SkillboxCore

final class ClaudePluginTests: AgentboxTestCase {
    /// The service runs a stand-in `claude` that writes `<real cwd>|<arguments>` to `root/claude.log`,
    /// so no test reaches the real CLI; `failingClaude` makes it refuse every call.
    private func makeService(failingClaude: Bool = false) throws -> (SkillboxService, URL) {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try makeFolder(root)
        let script = root.appending(path: "claude")
        try "#!/bin/sh\necho \"$(pwd -P)|$*\" >> '\(root.path)/claude.log'\n\(failingClaude ? "echo odmowa; exit 1\n" : "")"
            .write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        return (try SkillboxService(root: root.appending(path: "data"), claudeHome: root, claude: script.path), root)
    }

    private func claudeCalls(_ root: URL) -> [String] {
        ((try? String(contentsOf: root.appending(path: "claude.log"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }

    /// The folder as `pwd -P` prints it: /var is /private/var.
    private func real(_ url: URL) -> String { String(cString: realpath(url.path, nil)) }

    /// What Claude Code writes after `claude plugin install --scope project` in `projectURL`.
    private func recordInstall(_ plugin: String, in projectURL: URL, home: URL) throws {
        try recordInstalls([(plugin, projectURL)], home: home)
    }

    private func recordInstalls(_ installs: [(plugin: String, project: URL)], home: URL) throws {
        let folder = home.appending(path: ".claude/plugins")
        try makeFolder(folder)
        let plugins = Dictionary(grouping: installs, by: \.plugin).mapValues { $0.map { ["scope": "project", "projectPath": $0.project.path] } }
        try JSONSerialization.data(withJSONObject: ["version": 2, "plugins": plugins]).write(to: folder.appending(path: "installed_plugins.json"))
    }

    private func makeFolder(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    // MARK: Inheritance

    func testPluginSelectionAppliesToTheProjectThatWasEditedOnly() async throws {
        let (service, root) = try makeService()
        let folder = root.appending(path: "group")
        for name in ["a", "b"] { try makeFolder(folder.appending(path: name)) }
        _ = try await service.addProjectRoot(
            ProjectRoot(name: "group", path: folder.path),
            folders: [folder.appending(path: "a").path, folder.appending(path: "b").path],
            selection: AttachmentSelection(tools: [.claude])
        )
        let definition = ClaudePluginDefinition(name: "seo", marketplace: "vendor/seo", plugin: "seo@vendor-seo")
        try await service.addLibraryClaudePlugin(definition)
        let projects = try await service.listProjects()
        let a = try XCTUnwrap(projects.first { $0.name == "a" })
        let b = try XCTUnwrap(projects.first { $0.name == "b" })

        try await service.setClaudePluginSelection(projectID: a.id, ids: [definition.id])

        let selectedForA = try await service.selectedClaudePluginIDs(projectID: a.id)
        XCTAssertEqual(selectedForA, [definition.id])
        let selectedForB = try await service.selectedClaudePluginIDs(projectID: b.id)
        XCTAssertTrue(selectedForB.isEmpty)
    }

    func testAProjectWithItsOwnSettingsKeepsItsPluginSelectionToItself() async throws {
        let (service, root) = try makeService()
        let first = root.appending(path: "first"), second = root.appending(path: "second")
        try makeFolder(first); try makeFolder(second)
        let one = try await service.addProject(name: "first", path: first.path, tools: [.claude])
        let two = try await service.addProject(name: "second", path: second.path, tools: [.claude])
        let definition = ClaudePluginDefinition(name: "seo", marketplace: "vendor/seo", plugin: "seo@vendor-seo")
        try await service.addLibraryClaudePlugin(definition)

        try await service.setClaudePluginSelection(projectID: one.id, ids: [definition.id])

        let selectedForOne = try await service.selectedClaudePluginIDs(projectID: one.id)
        let selectedForTwo = try await service.selectedClaudePluginIDs(projectID: two.id)
        XCTAssertEqual(selectedForOne, [definition.id])
        XCTAssertTrue(selectedForTwo.isEmpty)
    }

    // MARK: Installation

    /// Claude Code's CLI costs about 3.5 s per plugin whether or not the plugin is already there,
    /// and synchronization runs it for every project. A plugin the project already declares must
    /// therefore never reach the CLI — here the identifier is deliberately one no marketplace has,
    /// so touching the CLI at all (or failing to find it) would fail the test.
    func testAlreadyDeclaredPluginIsNotReinstalled() async throws {
        let (service, root) = try makeService()
        let projectURL = root.appending(path: "project")
        try makeFolder(projectURL.appending(path: ".claude"))
        let settings = projectURL.appending(path: ".claude/settings.json")
        try #"{"enabledPlugins":{"ghost@nowhere":true}}"#.write(to: settings, atomically: true, encoding: .utf8)
        try recordInstall("ghost@nowhere", in: projectURL, home: root)
        let project = try await service.addProject(name: "project", path: projectURL.path, tools: [.claude])
        let definition = ClaudePluginDefinition(name: "ghost", marketplace: "", plugin: "ghost@nowhere")
        try await service.addLibraryClaudePlugin(definition)
        try await service.setClaudePluginSelection(projectID: project.id, ids: [definition.id])

        try await service.applyLibraryClaudePlugins(projectPath: projectURL.path, ids: [definition.id])

        XCTAssertEqual(try String(contentsOf: settings, encoding: .utf8), #"{"enabledPlugins":{"ghost@nowhere":true}}"#)
    }

    // MARK: Update

    /// Only a copy Claude Code recorded as installed can be updated; it is addressed by the recorded
    /// `plugin@marketplace` id even when the definition names the plugin alone.
    func testUpdatePlanCoversInstalledCopiesOfSelectedPluginsOnly() async throws {
        let (service, root) = try makeService()
        let installedURL = root.appending(path: "installed"), missingURL = root.appending(path: "missing")
        try makeFolder(installedURL); try makeFolder(missingURL)
        try recordInstall("seo@vendor-seo", in: installedURL, home: root)
        let installed = try await service.addProject(name: "installed", path: installedURL.path, tools: [.claude])
        let missing = try await service.addProject(name: "missing", path: missingURL.path, tools: [.claude])
        let seo = ClaudePluginDefinition(name: "seo", marketplace: "vendor/seo", plugin: "seo")
        let other = ClaudePluginDefinition(name: "other", marketplace: "", plugin: "other@vendor")
        try await service.addLibraryClaudePlugin(seo); try await service.addLibraryClaudePlugin(other)
        try await service.setClaudePluginSelection(projectID: installed.id, ids: [seo.id, other.id])
        try await service.setClaudePluginSelection(projectID: missing.id, ids: [seo.id])

        let all = try await service.claudePluginUpdates(ids: nil)
        XCTAssertEqual(all, [ClaudePluginUpdate(project: "installed", path: installedURL.path, plugin: "seo@vendor-seo", scope: .project)])
        let onlyOther = try await service.claudePluginUpdates(ids: [other.id])
        XCTAssertTrue(onlyOther.isEmpty)
    }

    // MARK: Removal

    func testDeletingALibraryDefinitionClearsEverySelectionPointingAtIt() async throws {
        let (service, root) = try makeService()
        let projectURL = root.appending(path: "project")
        try makeFolder(projectURL)
        let project = try await service.addProject(name: "project", path: projectURL.path, tools: [.claude])
        let definition = ClaudePluginDefinition(name: "seo", marketplace: "vendor/seo", plugin: "seo@vendor-seo")
        try await service.addLibraryClaudePlugin(definition)
        try await service.setClaudePluginSelection(projectID: project.id, ids: [definition.id])

        try await service.deleteLibraryClaudePlugin(id: definition.id)

        let library = try await service.libraryClaudePlugins()
        let selected = try await service.selectedClaudePluginIDs(projectID: project.id)
        XCTAssertTrue(library.isEmpty)
        XCTAssertTrue(selected.isEmpty)
    }

    // MARK: Uninstall

    /// The leftover `projectPath` entry is what this prevents: once the folder is gone, Claude Code
    /// can no longer remove it. A plugin installed by hand, outside the library, stays.
    func testRemovingAProjectUninstallsItsSelectedPluginsInItsFolder() async throws {
        let (service, root) = try makeService()
        let projectURL = root.appending(path: "project")
        try makeFolder(projectURL)
        try recordInstalls([("seo@vendor-seo", projectURL), ("manual@other", projectURL)], home: root)
        let project = try await service.addProject(name: "project", path: projectURL.path, tools: [.claude])
        let seo = ClaudePluginDefinition(name: "seo", marketplace: "vendor/seo", plugin: "seo")
        try await service.addLibraryClaudePlugin(seo)
        try await service.setClaudePluginSelection(projectID: project.id, ids: [seo.id])

        let removal = try await service.deleteProject(id: project.id)

        XCTAssertEqual(claudeCalls(root), ["\(real(projectURL))|plugin uninstall seo@vendor-seo --scope project --yes"])
        XCTAssertEqual(removal.removed.map(\.plugin), ["seo@vendor-seo"])
        let projects = try await service.listProjects()
        XCTAssertTrue(projects.isEmpty)
    }

    /// Unticking only changes the selection; the next synchronization uninstalls. A library plugin
    /// the project never selected is left alone even though Claude Code has it installed there.
    func testAnUntickedPluginIsUninstalledByTheNextSync() async throws {
        let (service, root) = try makeService()
        let projectURL = root.appending(path: "project")
        try makeFolder(projectURL.appending(path: ".claude"))
        try #"{"enabledPlugins":{"seo@vendor-seo":true,"other@vendor":true}}"#.write(to: projectURL.appending(path: ".claude/settings.json"), atomically: true, encoding: .utf8)
        try recordInstalls([("seo@vendor-seo", projectURL), ("other@vendor", projectURL)], home: root)
        let project = try await service.addProject(name: "project", path: projectURL.path, tools: [.claude])
        let seo = ClaudePluginDefinition(name: "seo", marketplace: "vendor/seo", plugin: "seo@vendor-seo")
        let other = ClaudePluginDefinition(name: "other", marketplace: "", plugin: "other@vendor")
        try await service.addLibraryClaudePlugin(seo); try await service.addLibraryClaudePlugin(other)
        try await service.setClaudePluginSelection(projectID: project.id, ids: [seo.id])
        try await service.syncProjectTransaction(projectID: project.id)
        XCTAssertTrue(claudeCalls(root).isEmpty, "zainstalowany plugin nie wymaga CLI")

        var patch = SkillboxService.SelectionPatch(); patch.removedClaudePluginIDs = [seo.id]
        try await service.updateSelection(patch, for: .project(project.id))
        XCTAssertTrue(claudeCalls(root).isEmpty, "sam wybór niczego nie odinstalowuje")
        try await service.syncProjectTransaction(projectID: project.id)

        XCTAssertEqual(claudeCalls(root), ["\(real(projectURL))|plugin uninstall seo@vendor-seo --scope project --yes"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: projectURL.appending(path: ".skillbox/plugins-manifest.json").path))
    }

    func testDeletingADefinitionUninstallsItOnlyWhereItWasSelected() async throws {
        let (service, root) = try makeService()
        let chosenURL = root.appending(path: "chosen"), manualURL = root.appending(path: "manual")
        try makeFolder(chosenURL); try makeFolder(manualURL)
        try recordInstalls([("seo@vendor-seo", chosenURL), ("seo@vendor-seo", manualURL)], home: root)
        let chosen = try await service.addProject(name: "chosen", path: chosenURL.path, tools: [.claude])
        _ = try await service.addProject(name: "manual", path: manualURL.path, tools: [.claude])
        let seo = ClaudePluginDefinition(name: "seo", marketplace: "vendor/seo", plugin: "seo@vendor-seo")
        try await service.addLibraryClaudePlugin(seo)
        try await service.setClaudePluginSelection(projectID: chosen.id, ids: [seo.id])

        try await service.deleteLibraryClaudePlugin(id: seo.id)

        XCTAssertEqual(claudeCalls(root), ["\(real(chosenURL))|plugin uninstall seo@vendor-seo --scope project --yes"])
    }

    func testAPluginClaudeRefusesToUninstallIsReportedAndTheProjectIsRemovedAnyway() async throws {
        let (service, root) = try makeService(failingClaude: true)
        let projectURL = root.appending(path: "project")
        try makeFolder(projectURL)
        try recordInstall("seo@vendor-seo", in: projectURL, home: root)
        let project = try await service.addProject(name: "project", path: projectURL.path, tools: [.claude])
        let seo = ClaudePluginDefinition(name: "seo", marketplace: "", plugin: "seo@vendor-seo")
        try await service.addLibraryClaudePlugin(seo)
        try await service.setClaudePluginSelection(projectID: project.id, ids: [seo.id])

        let removal = try await service.deleteProject(id: project.id)

        XCTAssertEqual(removal.failed.map(\.project), ["project"])
        XCTAssertTrue(removal.removed.isEmpty)
        let projects = try await service.listProjects()
        XCTAssertTrue(projects.isEmpty)
    }

    // MARK: Library validation

    func testCorrectingADefinitionKeepsItsIdentitySoSelectionsFollowTheChange() async throws {
        let (service, root) = try makeService()
        let projectURL = root.appending(path: "project")
        try makeFolder(projectURL)
        let project = try await service.addProject(name: "project", path: projectURL.path, tools: [.claude])
        let definition = ClaudePluginDefinition(name: "seo", marketplace: "vendor/seo", plugin: "sao@vendor-seo")
        try await service.addLibraryClaudePlugin(definition)
        try await service.setClaudePluginSelection(projectID: project.id, ids: [definition.id])

        var corrected = definition
        corrected.plugin = "seo@vendor-seo"
        try await service.updateLibraryClaudePlugin(corrected)

        let identifiers = try await service.libraryClaudePlugins().map(\.plugin)
        let selected = try await service.selectedClaudePluginIDs(projectID: project.id)
        XCTAssertEqual(identifiers, ["seo@vendor-seo"])
        XCTAssertEqual(selected, [definition.id])
    }

    func testALibraryDefinitionNeedsAnIdentifierAndAUniqueName() async throws {
        let (service, _) = try makeService()
        try await service.addLibraryClaudePlugin(ClaudePluginDefinition(name: "SEO", marketplace: "vendor/seo", plugin: "seo@vendor-seo"))

        do {
            try await service.addLibraryClaudePlugin(ClaudePluginDefinition(name: "inne", marketplace: "vendor/seo", plugin: "   "))
            XCTFail("a definition without an identifier cannot be installed by anything")
        } catch {}
        do {
            try await service.addLibraryClaudePlugin(ClaudePluginDefinition(name: "seo", marketplace: "vendor/other", plugin: "other@vendor"))
            XCTFail("two definitions with the same name are indistinguishable in every picker")
        } catch {}

        let library = try await service.libraryClaudePlugins()
        XCTAssertEqual(library.count, 1)
    }

    func testDefinitionValuesAreStoredTrimmed() async throws {
        let (service, _) = try makeService()
        try await service.addLibraryClaudePlugin(ClaudePluginDefinition(name: "  seo  ", marketplace: " vendor/seo ", plugin: " seo@vendor-seo "))
        let library = try await service.libraryClaudePlugins()
        let stored = try XCTUnwrap(library.first)
        XCTAssertEqual(stored.name, "seo")
        XCTAssertEqual(stored.marketplace, "vendor/seo")
        XCTAssertEqual(stored.plugin, "seo@vendor-seo")
    }

    // MARK: Reading Claude's settings

    func testEnabledPluginsAreReadFromEveryShapeExceptAnExplicitNull() {
        XCTAssertEqual(SkillboxService.enabledFlag(true), true)
        XCTAssertEqual(SkillboxService.enabledFlag(false), false)
        XCTAssertEqual(SkillboxService.enabledFlag(["enabled": false] as [String: Any]), false)
        XCTAssertEqual(SkillboxService.enabledFlag(["config": ["key": "value"]] as [String: Any]), true)
        XCTAssertEqual(SkillboxService.enabledFlag("false"), false)
        XCTAssertEqual(SkillboxService.enabledFlag("true"), true)
        XCTAssertEqual(SkillboxService.enabledFlag(42), true)
        XCTAssertNil(SkillboxService.enabledFlag(NSNull()))
    }

    func testAPluginDeclaredAsAnObjectIsStillListedForTheProject() async throws {
        let (service, root) = try makeService()
        let projectURL = root.appending(path: "project")
        try makeFolder(projectURL.appending(path: ".claude"))
        try #"{"enabledPlugins": {"seo@vendor": {"config": {"lang": "pl"}}, "old@vendor": null}}"#
            .write(to: projectURL.appending(path: ".claude/settings.json"), atomically: true, encoding: .utf8)

        let plugins = try await service.claudePlugins(projectPath: projectURL.path)

        XCTAssertEqual(plugins, [ClaudePlugin(id: "seo@vendor", scope: .project, enabled: true)])
    }

    // MARK: Preview and status

    func testSelectedPluginMissingFromTheProjectIsReportedAsPendingWork() async throws {
        let (service, root) = try makeService()
        let projectURL = root.appending(path: "project")
        try makeFolder(projectURL)
        let project = try await service.addProject(name: "project", path: projectURL.path, tools: [.claude])
        let definition = ClaudePluginDefinition(name: "seo", marketplace: "vendor/seo", plugin: "seo@vendor-seo")
        try await service.addLibraryClaudePlugin(definition)
        try await service.setClaudePluginSelection(projectID: project.id, ids: [definition.id])

        let pending = try await service.previewProjectSync(projectID: project.id)
        XCTAssertEqual(pending.missingPlugins.map(\.name), ["seo"])
        let pendingStatuses = try await service.projectStatuses()
        let pendingStatus = try XCTUnwrap(pendingStatuses.first)
        guard case .pending = pendingStatus.state else { return XCTFail("a plugin waiting to be installed is pending work") }

        try makeFolder(projectURL.appending(path: ".claude"))
        try #"{"enabledPlugins": {"seo@vendor-seo": true}}"#
            .write(to: projectURL.appending(path: ".claude/settings.json"), atomically: true, encoding: .utf8)

        // Declared (from Git, another Mac) but never installed here: still work for `claude plugin install`.
        let declaredOnly = try await service.previewProjectSync(projectID: project.id)
        XCTAssertEqual(declaredOnly.missingPlugins.map(\.name), ["seo"])

        try recordInstall("seo@vendor-seo", in: projectURL, home: root)
        let applied = try await service.previewProjectSync(projectID: project.id)
        XCTAssertTrue(applied.missingPlugins.isEmpty)
        XCTAssertEqual(applied.plugins.map(\.isInstalled), [true])
        let appliedStatuses = try await service.projectStatuses()
        XCTAssertEqual(appliedStatuses.first?.state, .synced)
    }

    func testADefinitionNamingOnlyThePluginMatchesClaudesFullIdentifier() {
        let definition = ClaudePluginDefinition(name: "seo", marketplace: "vendor/seo", plugin: "seo")
        let installed = [ClaudePlugin(id: "seo@vendor-seo", scope: .project, enabled: true)]

        XCTAssertTrue(SkillboxService.isDeclared(definition, among: installed))
        XCTAssertFalse(SkillboxService.isDeclared(definition, among: [ClaudePlugin(id: "seo@vendor-seo", scope: .local, enabled: true)]))
        XCTAssertFalse(SkillboxService.isDeclared(definition, among: [ClaudePlugin(id: "seonic@vendor-seo", scope: .project, enabled: true)]))
    }

    func testAPluginDeclaredButDisabledCountsAsInstalledSoTheProjectStopsReportingWork() {
        let definition = ClaudePluginDefinition(name: "seo", marketplace: "vendor/seo", plugin: "seo@vendor-seo")
        let installed = [ClaudePlugin(id: "seo@vendor-seo", scope: .project, enabled: false)]

        XCTAssertTrue(SkillboxService.isDeclared(definition, among: installed))
        XCTAssertTrue(SkillboxService.isReady(definition, declared: installed, present: []))
        // Installed for this project but no longer declared: install again so the declaration returns.
        XCTAssertFalse(SkillboxService.isReady(definition, declared: [], present: [ClaudePlugin(id: "seo@vendor-seo", scope: .project, enabled: true)]))
    }

    func testOnlyThisProjectsEntriesInClaudesInstallRecordCount() async throws {
        let (service, root) = try makeService()
        let projectURL = root.appending(path: "project")
        try makeFolder(projectURL)
        try recordInstall("seo@vendor-seo", in: root.appending(path: "other"), home: root)

        let mine = try await service.installedClaudePlugins(projectPath: projectURL.path)
        XCTAssertTrue(mine.isEmpty)

        try recordInstall("seo@vendor-seo", in: projectURL, home: root)
        let after = try await service.installedClaudePlugins(projectPath: projectURL.path)
        XCTAssertEqual(after, [ClaudePlugin(id: "seo@vendor-seo", scope: .project, enabled: true)])
    }

    // MARK: Rollback

    /// The path behind "Dodaj wiele" has to carry a plugin choice. `pruned` rewrites most of a
    /// selection on save, so this pins down that it leaves the plugin ids alone on the way through.
    func testPluginChoiceSurvivesBatchAddedFolders() async throws {
        let (service, root) = try makeService()
        let folder = root.appending(path: "grupa")
        try makeFolder(folder.appending(path: "alpha"))
        let plugin = ClaudePluginDefinition(name: "Formatter", marketplace: "vendor", plugin: "formatter")
        try await service.addLibraryClaudePlugin(plugin)
        let stored = try await service.libraryClaudePlugins()
        let id = try XCTUnwrap(stored.first).id

        // A folder added with a plugin choice copies it to its projects.
        _ = try await service.addProjectRoot(
            ProjectRoot(name: "grupa", path: folder.path),
            folders: [folder.appending(path: "alpha").path],
            selection: AttachmentSelection(tools: [.claude], claudePluginIDs: [id])
        )
        let projects = try await service.listProjects()
        let project = try XCTUnwrap(projects.first)
        let copied = try await service.selectedClaudePluginIDs(projectID: project.id)
        XCTAssertEqual(copied, [id])
    }
    func testAFailedPluginInstallRestoresClaudesSettingsFiles() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let project = root.appending(path: "project")
        try FileManager.default.createDirectory(at: project.appending(path: ".claude"), withIntermediateDirectories: true)
        let shared = project.appending(path: ".claude/settings.json")
        try #"{"enabledPlugins": {}}"#.write(to: shared, atomically: true, encoding: .utf8)

        let snapshot = try FileRollback(files: SkillboxService.claudeSettingsFiles(project))
        // What Claude Code would have written before a later plugin in the same run failed.
        XCTAssertThrowsError(try snapshot.perform {
            try #"{"enabledPlugins": {"seo@vendor": true}}"#.write(to: shared, atomically: true, encoding: .utf8)
            try #"{"enabledPlugins": {"local@vendor": true}}"#.write(to: project.appending(path: ".claude/settings.local.json"), atomically: true, encoding: .utf8)
            throw SkillboxError.commandFailed("test instalacji")
        })

        XCTAssertEqual(try String(contentsOf: shared, encoding: .utf8), #"{"enabledPlugins": {}}"#)
        XCTAssertFalse(FileManager.default.fileExists(atPath: project.appending(path: ".claude/settings.local.json").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: snapshot.directory.path))
    }
}
