import XCTest
@testable import SkillboxCore

/// Everything the window can change, reachable from the terminal too.
final class CommandLineParityTests: AgentboxTestCase {
    private func library() throws -> (SkillboxService, URL) {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return (try SkillboxService(root: root.appending(path: "data")), root)
    }

    private func addSkill(_ id: String, root: URL, service: SkillboxService) async throws {
        let source = root.appending(path: "source/\(id)")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try "skill \(id)".write(to: source.appending(path: "SKILL.md"), atomically: true, encoding: .utf8)
        _ = try await AgentboxCommand.run(["add", source.path], service: service)
    }

    private func run(_ args: [String], _ service: SkillboxService) async throws -> [String] {
        try await AgentboxCommand.run(args, service: service)
    }

    /// „Ustawienia: Z folderu → Własne” and back, which only the window could do.
    func testProjectSwitchesBetweenFolderAndOwnSettings() async throws {
        let (service, root) = try library()
        try await addSkill("notes", root: root, service: service)
        let folder = root.appending(path: "praca")
        try FileManager.default.createDirectory(at: folder.appending(path: "sklep"), withIntermediateDirectories: true)
        _ = try await run(["project", "root-add", "praca", folder.path, "--tools", "claude", "--skills", "notes", "--folders", "sklep"], service)
        let folderIDLoaded = try await service.projectRoots().first
        let folderID = try XCTUnwrap(folderIDLoaded).id
        try await service.setDisabledGlobalServers(selectionID: folderID, tool: .claude, names: ["apple-mail"])

        // While it follows the folder, its attachments are refused with both ways out.
        do {
            _ = try await run(["project", "set", "sklep", "--skills", ""], service)
            XCTFail("projekt dziedziczący nie może mieć własnego wyboru")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("project own sklep"), error.localizedDescription)
            XCTAssertTrue(error.localizedDescription.contains("root-set praca"), error.localizedDescription)
        }

        _ = try await run(["project", "own", "sklep"], service)
        let projectLoaded = try await service.storedProjects().first
        let project = try XCTUnwrap(projectLoaded)
        XCTAssertEqual(project.overridesRoot, true)
        // It starts from exactly what it inherited, global-server opt-outs included.
        let own = try await service.storedSelection(for: .project(project.id))
        XCTAssertEqual(own.skillIDs, ["notes"])
        XCTAssertEqual(own.tools, [.claude])
        let optOuts = try await service.disabledGlobalServers(selectionID: project.id)
        XCTAssertEqual(optOuts, [.claude: ["apple-mail"]])

        // Now its own choice can change, and the folder's stays.
        _ = try await run(["project", "set", "sklep", "--skills", ""], service)
        let changed = try await service.storedSelection(for: .project(project.id))
        XCTAssertEqual(changed.skillIDs, [])
        let folderSelection = try await service.storedSelection(for: .root(folderID))
        XCTAssertEqual(folderSelection.skillIDs, ["notes"])

        // Going back drops the own choice, so it asks first.
        _ = try await run(["project", "follow", "sklep"], service)
        let stillOwn = try await service.storedProjects().first?.overridesRoot
        XCTAssertEqual(stillOwn, true, "bez --yes nic się nie zmienia")
        _ = try await run(["project", "follow", "sklep", "--yes"], service)
        let followingLoaded = try await service.storedProjects().first
        let following = try XCTUnwrap(followingLoaded)
        XCTAssertNil(following.overridesRoot)
        let resolvedLoaded = try await service.listProjects().first
        let resolved = try XCTUnwrap(resolvedLoaded)
        XCTAssertEqual(resolved.skillIDs, ["notes"])
    }

    /// `project set` changes only what it names — `--tools` used to be impossible, and `--tags`
    /// alone cleared the picked skills.
    func testProjectSetChangesOnlyWhatItNames() async throws {
        let (service, root) = try library()
        try await addSkill("alpha", root: root, service: service)
        try await addSkill("beta", root: root, service: service)
        let folder = root.appending(path: "app")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = try await run(["project", "add", "app", folder.path, "--tools", "claude"], service)
        _ = try await run(["project", "set", "app", "--skills", "alpha"], service)
        _ = try await run(["project", "set", "app", "--tags", "web", "--tools", "claude,codex", "--gitignore", "on"], service)

        let projectLoaded = try await service.storedProjects().first

        var project = try XCTUnwrap(projectLoaded)
        var selection = try await service.storedSelection(for: .project(project.id))
        XCTAssertEqual(selection.skillIDs, ["alpha"])
        XCTAssertEqual(selection.skillTags, ["web"])
        XCTAssertEqual(selection.tools, [.claude, .codex])
        XCTAssertEqual(project.manageGitignore, true)

        // A typo stops the whole command.
        await XCTAssertThrowsErrorAsync(try await self.run(["project", "set", "app", "--exclude", "nieznany", "--name", "inna"], service))
        await XCTAssertThrowsErrorAsync(try await self.run(["project", "set", "app", "--gitignore", "tak"], service))
        let projectReloaded = try await service.storedProjects().first
        project = try XCTUnwrap(projectReloaded)
        XCTAssertEqual(project.name, "app")

        _ = try await run(["project", "set", "app", "--name", "sklep", "--exclude", "beta"], service)
        let renamed = try await service.storedProjects().first
        project = try XCTUnwrap(renamed)
        selection = try await service.storedSelection(for: .project(project.id))
        XCTAssertEqual(project.name, "sklep")
        XCTAssertEqual(selection.excludedSkillIDs, ["beta"])
    }

    func testFolderSettingsAndProjectDefaults() async throws {
        let (service, root) = try library()
        try await addSkill("notes", root: root, service: service)
        _ = try await run(["mcp", "server", "add", "context7", "--command", "npx"], service)
        let folder = root.appending(path: "praca")
        try FileManager.default.createDirectory(at: folder.appending(path: "sklep"), withIntermediateDirectories: true)
        _ = try await run(["project", "root-add", "praca", folder.path, "--tools", "claude", "--folders", "sklep"], service)

        _ = try await run(["project", "root-set", "praca", "--skills", "notes", "--servers", "context7", "--watch", "off", "--name", "firma"], service)
        await XCTAssertThrowsErrorAsync(try await self.run(["project", "root-set", "firma", "--servers", "brak"], service))
        let folderRootLoaded = try await service.projectRoots().first
        let folderRoot = try XCTUnwrap(folderRootLoaded)
        XCTAssertEqual(folderRoot.name, "firma")
        XCTAssertFalse(folderRoot.watchesNewFolders)
        let selection = try await service.storedSelection(for: .root(folderRoot.id))
        XCTAssertEqual(selection.skillIDs, ["notes"])
        XCTAssertEqual(selection.serverIDs.count, 1)
        // The project following it sees the change.
        let projectLoaded = try await service.listProjects().first
        let project = try XCTUnwrap(projectLoaded)
        XCTAssertEqual(project.skillIDs, ["notes"])

        _ = try await run(["project", "root-remove", "firma"], service)
        let roots = try await service.projectRoots()
        XCTAssertTrue(roots.isEmpty)
        let keptLoaded = try await service.listProjects().first
        let kept = try XCTUnwrap(keptLoaded)
        XCTAssertEqual(kept.skillIDs, ["notes"], "projekt zachowuje to, co dziedziczył")

        _ = try await run(["project", "defaults", "--tools", "codex", "--skills", "notes"], service)
        let shown = try await run(["project", "defaults"], service)
        XCTAssertTrue(shown.contains("skille\tnotes"), shown.description)
        let other = root.appending(path: "inny")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        _ = try await run(["project", "add", "inny", other.path, "--defaults"], service)
        let addedLoaded = try await service.storedProjects().first { $0.name == "inny" }
        let added = try XCTUnwrap(addedLoaded)
        XCTAssertEqual(added.tools, [.codex])
        XCTAssertEqual(added.skillIDs, ["notes"])
    }

    func testEditingSkillsDocsAndServers() async throws {
        let (service, root) = try library()
        try await addSkill("notes", root: root, service: service)
        let text = root.appending(path: "nowy.md")
        try "nowa treść".write(to: text, atomically: true, encoding: .utf8)
        _ = try await run(["edit", "notes", "--file", text.path], service)
        let skillDirectory = root.appending(path: "data/skills/notes/SKILL.md")
        XCTAssertEqual(try String(contentsOf: skillDirectory, encoding: .utf8), "nowa treść")

        _ = try await run(["docs", "new", "zasady"], service)
        _ = try await run(["docs", "edit", "zasady", "--name", "Zasady", "--file", text.path], service)
        let docLoaded = try await service.docsConfiguration().docs.first
        let doc = try XCTUnwrap(docLoaded)
        XCTAssertEqual(doc.name, "Zasady")
        XCTAssertEqual(doc.content, "nowa treść")

        let json = root.appending(path: "mcp.json")
        try #"{"mcpServers":{"context7":{"command":"npx","args":["-y","pkg"],"env":{"TOKEN":"dummy-secret"}}}}"#.write(to: json, atomically: true, encoding: .utf8)
        let preview = try await run(["mcp", "import", json.path], service)
        XCTAssertTrue(preview.joined(separator: "\n").contains("context7"), preview.description)
        let beforeImport = try await service.mcpConfiguration().servers
        XCTAssertTrue(beforeImport.isEmpty, "bez --yes nic nie zapisano")
        await XCTAssertThrowsErrorAsync(try await self.run(["mcp", "import", json.path, "--servers", "contex7", "--yes"], service))
        let afterTypo = try await service.mcpConfiguration().servers
        XCTAssertTrue(afterTypo.isEmpty, "literówka w --servers niczego nie importuje")
        _ = try await run(["mcp", "import", json.path, "--yes"], service)
        _ = try await run(["mcp", "server", "disable", "context7"], service)
        _ = try await run(["mcp", "server", "tag", "context7", "Docs"], service)
        _ = try await run(["mcp", "server", "duplicate", "context7", "context7-kopia"], service)
        let servers = try await service.mcpConfiguration().servers
        let server = try XCTUnwrap(servers.first { $0.name == "context7" })
        XCTAssertFalse(server.enabled)
        XCTAssertEqual(server.tags, ["docs"])
        XCTAssertEqual(servers.count, 2)

        let exported = try await run(["mcp", "export", "context7"], service).joined()
        XCTAssertTrue(exported.contains("\"pkg\""), exported)
        let edited = root.appending(path: "server.json")
        try #"{"command":"uvx","args":["inny"]}"#.write(to: edited, atomically: true, encoding: .utf8)
        _ = try await run(["mcp", "server", "edit", "context7", "--file", edited.path], service)
        let savedLoaded = try await service.mcpConfiguration().servers.first { $0.name == "context7" }
        let saved = try XCTUnwrap(savedLoaded)
        XCTAssertEqual(saved.command, "uvx")
        XCTAssertFalse(saved.enabled, "edycja JSON nie włącza serwera")
        XCTAssertEqual(saved.tags, ["docs"])
        let usage = try await run(["mcp", "usage", "context7"], service)
        XCTAssertTrue(usage[0].contains("nie jest przypisany"), usage.description)
    }

    func testBackupsAndSnapshotsFromTheTerminal() async throws {
        let (service, root) = try library()
        try await addSkill("notes", root: root, service: service)
        let created = try await run(["backup", "create"], service)
        let name = try XCTUnwrap(created.first?.components(separatedBy: ": ").last)
        let listed = try await run(["backup", "list"], service)
        XCTAssertTrue(listed.contains { $0.hasPrefix(name) }, listed.description)

        _ = try await run(["delete", "notes"], service)
        _ = try await run(["backup", "restore", name], service)
        let withoutYes = try await service.listSkills()
        XCTAssertTrue(withoutYes.isEmpty, "bez --yes nic nie przywrócono")
        _ = try await run(["backup", "restore", name, "--yes"], service)
        let restored = try await service.listSkills().map(\.id)
        XCTAssertEqual(restored, ["notes"])

        let snapshots = try await run(["snapshot", "list"], service)
        XCTAssertFalse(snapshots.isEmpty)
        await XCTAssertThrowsErrorAsync(try await self.run(["backup", "restore"], service))
    }

    func testRepositoryNameKeepsTheOwner() {
        XCTAssertEqual(SkillSource(kind: .git, location: "https://github.com/ChromeDevTools/chrome-devtools-mcp").repositoryName, "ChromeDevTools/chrome-devtools-mcp")
        XCTAssertEqual(SkillSource(kind: .git, location: "https://github.com/anthropics/skills.git/").repositoryName, "anthropics/skills")
        XCTAssertEqual(SkillSource(kind: .git, location: "git@github.com:anthropics/skills.git").repositoryName, "anthropics/skills")
        XCTAssertNil(SkillSource(kind: .local, location: "/tmp/notes").repositoryName)
    }

    /// Help and completion come from one list; every command in it must answer `--help` with its
    /// own usage, and a group without a command is a usage error that lists the group.
    func testEveryCommandHasHelpAndCompletion() async throws {
        let (service, _) = try library()
        for spec in AgentboxCommand.commands {
            let help = try await run(spec.path + ["--help"], service)
            XCTAssertTrue(help[0].hasPrefix("Użycie: \(spec.usage)") || help[0].hasPrefix("Użycie: agentbox \(spec.path.joined(separator: " ")) <polecenie>"), "\(spec.path): \(help[0])")
        }
        for group in AgentboxCommand.groups where group.name != "library" {
            do { _ = try await run([group.name], service); XCTFail("\(group.name) bez polecenia") }
            catch let usage as AgentboxCommand.UsageError { XCTAssertTrue(usage.localizedDescription.hasPrefix("Użycie: agentbox \(group.name)"), usage.localizedDescription) }
        }
        let script = try await run(["completion", "zsh"], service).joined()
        for word in ["project", "own", "follow", "root-set", "server", "--defaults", "--exclude", "compdef _agentbox agentbox"] {
            XCTAssertTrue(script.contains(word), word)
        }
    }

    /// The window and the CLI share `~/.config/agentbox/root`; `library move` writes it, and a
    /// shell that overrides the library with SKILLBOX_HOME is refused instead of ignored.
    func testLibraryCommandShowsAndMovesThroughTheSharedFile() async throws {
        let (service, root) = try library()
        let home = root.appending(path: "home")
        try await addSkill("notes", root: root, service: service)
        let shown = try await AgentboxCommand.run(["library"], service: service, home: home, environment: [:])
        XCTAssertEqual(shown, ["\(root.appending(path: "data").path)\tfolder domyślny"])

        let target = root.appending(path: "nowa")
        _ = try await AgentboxCommand.run(["library", "move", target.path], service: service, home: home, environment: [:])
        XCTAssertEqual(try AgentboxRootPreference.load(home: home)?.path, target.standardizedFileURL.path)
        let copied = try await SkillboxService(root: target).listSkills().map(\.id)
        XCTAssertEqual(copied, ["notes"], "pusty folder dostaje kopię biblioteki")

        await XCTAssertThrowsErrorAsync(try await AgentboxCommand.run(["library", "move", root.path], service: service, home: home, environment: ["SKILLBOX_HOME": "/x"]))
        XCTAssertEqual(try AgentboxRootPreference.load(home: home)?.path, target.standardizedFileURL.path, "odmowa niczego nie zapisuje")
    }

    func testWindowChoiceMovesToTheSharedFileOnce() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        XCTAssertNil(try AgentboxRootPreference.adoptLegacyChoice(nil, home: home))
        XCTAssertNil(try AgentboxRootPreference.adoptLegacyChoice("/biblioteka/okna", home: home), "jedyny zapis przechodzi do pliku")
        XCTAssertEqual(try AgentboxRootPreference.load(home: home)?.path, "/biblioteka/okna")
        XCTAssertNil(try AgentboxRootPreference.adoptLegacyChoice("/biblioteka/okna/", home: home), "ten sam folder to nie konflikt")
        XCTAssertEqual(try AgentboxRootPreference.adoptLegacyChoice("/inna", home: home), "/inna", "przy różnicy wygrywa plik, a stara wartość wraca do zgłoszenia")
        XCTAssertEqual(try AgentboxRootPreference.load(home: home)?.path, "/biblioteka/okna")
    }

    /// A library opened through SKILLBOX_HOME must not synchronize Ten Mac: it would write the real
    /// user directories. Refused before the selection is saved; the same command without the
    /// variable writes, which proves the refusal is what stopped it. Everything uses a temporary home.
    func testSyncGlobalRefusesALibraryOpenedThroughSkillboxHome() async throws {
        let (service, root) = try library()
        try await addSkill("notes", root: root, service: service)
        let home = root.appending(path: "home")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let args = ["sync", "global", "--skills", "notes", "--tools", "claude"]

        do {
            _ = try await AgentboxCommand.run(args, service: service, home: home, environment: ["SKILLBOX_HOME": root.path])
            XCTFail("sync global przy SKILLBOX_HOME musi odmówić")
        } catch { XCTAssertTrue(error.localizedDescription.contains("SKILLBOX_HOME"), error.localizedDescription) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: home.appending(path: ".claude").path), "nic nie trafiło do katalogu użytkownika")
        let untouched = try await service.storedSelection(for: .global)
        XCTAssertEqual(untouched.skillIDs, [], "odmowa nie zapisuje też wyboru")

        let preview = try await AgentboxCommand.run(args + ["--dry-run"], service: service, home: home, environment: ["SKILLBOX_HOME": root.path])
        XCTAssertTrue(preview.contains { $0.hasPrefix("claude: +1") }, "podgląd nadal działa: \(preview)")

        _ = try await AgentboxCommand.run(args, service: service, home: home, environment: [:])
        XCTAssertTrue(FileManager.default.fileExists(atPath: home.appending(path: ".claude/skills/notes/SKILL.md").path))
    }
}
