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

    func testAssignChangesOnlyNamedPlacesAndRequiresDocumentConsent() async throws {
        let (service, root) = try library()
        for id in ["one", "two"] {
            try await addSkill(id, root: root, service: service)
            _ = try await run(["docs", "new", id], service)
            let folder = root.appending(path: id)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            _ = try await service.addProject(name: id, path: folder.path)
        }
        _ = try await run(["plugin", "add", "seo", "seo@vendor"], service)
        _ = try await run(["mcp", "server", "add", "api", "--url", "https://example.test"], service)
        _ = try await run(["assign", "skill", "one", "--global", "on", "--add", "two"], service)
        _ = try await run(["assign", "skill", "two", "--add", "one,two"], service)
        _ = try await run(["assign", "skill", "one", "--global", "off", "--add", "one", "--remove", "two"], service)
        _ = try await run(["assign", "mcp", "api", "--add", "one"], service)
        _ = try await run(["assign", "plugin", "seo", "--add", "one"], service)
        _ = try await run(["assign", "doc", "one", "--global", "on"], service)
        for args in [["doc", "two", "--global", "on", "--add", "one"], ["mcp", "api", "--global", "on"],
                     ["plugin", "seo", "--global", "on"], ["skill", "one", "--add", "two,missing"],
                     ["skill", "one", "--add", "one", "--remove", "one"], ["skill", "missing", "--add", "two"]] {
            await XCTAssertThrowsErrorAsync(try await self.run(["assign"] + args, service))
        }
        let first = try await service.usage(ofSkill: "one")
        XCTAssertEqual(first, UsageReport(projects: ["one"]))
        let second = try await service.usage(ofSkill: "two")
        XCTAssertEqual(second.projects, ["one", "two"])
        let unchanged = try await service.usage(ofDoc: "two")
        XCTAssertTrue(unchanged.isUnused)
        _ = try await run(["assign", "doc", "two", "--global", "on", "--add", "one", "--replace"], service)
        let docs = try await service.usage(ofDoc: "two")
        XCTAssertEqual(docs, UsageReport(projects: ["one"], global: true))
        let projects = try await service.listProjects()
        let chosen = try await service.selection(for: .project(XCTUnwrap(projects.first { $0.name == "one" }).id))
        XCTAssertEqual(chosen.serverIDs.count, 1)
        XCTAssertEqual(chosen.claudePluginIDs?.count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appending(path: "one/AGENTS.md").path))
    }

    func testMovingAnEnvironmentValueRejectsOverriddenLibraryAndAmbiguousField() async throws {
        let (service, root) = try library()
        let server = MCPServer(name: "demo", transport: .stdio, command: "demo", literalEnvironment: ["KEY": "dummy-secret"])
        try await service.saveMCPServer(server)
        let args = ["mcp", "env", "demo", "KEY"]
        await XCTAssertThrowsErrorAsync(try await AgentboxCommand.run(args, service: service, home: root, environment: ["SKILLBOX_HOME": root.path]))
        let field = MCPManagedField(location: .environment, key: "KEY", classification: .literal)
        XCTAssertTrue(SkillboxService.losesVibeSupport(server, moving: field))
        var conflicting = server
        conflicting.literalHeaders = ["Key": "dummy-other"]
        try await service.saveMCPServer(conflicting)
        await XCTAssertThrowsErrorAsync(try await AgentboxCommand.run(args, service: service, home: root, environment: [:]))
        XCTAssertFalse(FileManager.default.fileExists(atPath: SkillboxService.mcpEnvironmentFile(home: root).path))
        let config = try await service.mcpConfiguration()
        XCTAssertEqual(config.servers.first?.literalEnvironment, server.literalEnvironment)
    }

    func testAssignmentImpactUsesSharedTargetsAndSupportedClients() {
        let places: Set<SelectionTarget> = [.project(UUID()), .project(UUID())]
        XCTAssertTrue(LibraryItemReference.skill("demo").impact(targets: places.union([.global]), tools: Tool.allCases).contains("katalogi: 8"))
        var server = MCPServer(name: "demo", transport: .sse)
        let item = LibraryItemReference.server(server.id)
        XCTAssertTrue(item.impact(targets: places, tools: Tool.allCases, server: server).contains("pliki MCP: 6"))
        server.enabled = false
        XCTAssertTrue(item.impact(targets: places, tools: Tool.allCases, server: server).contains("pliki MCP: 0"))
    }

    /// The bulk edit: several project names take the same choice in one command, without clobbering
    /// other fields that were not named.
    func testProjectSetAppliesTheSameChoiceToSeveralProjects() async throws {
        let (service, root) = try library()
        try await addSkill("notes", root: root, service: service)
        _ = try await run(["mcp", "server", "add", "alpha", "--url", "https://alpha.test/mcp"], service)
        _ = try await run(["mcp", "server", "add", "beta", "--url", "https://beta.test/mcp"], service)
        let folder = root.appending(path: "praca")
        for name in ["sklep", "blog"] { try FileManager.default.createDirectory(at: folder.appending(path: name), withIntermediateDirectories: true) }
        _ = try await run(["project", "root-add", "praca", folder.path, "--skills", "notes", "--servers", "alpha", "--folders", "sklep,blog"], service)
        let stored = try await service.storedProjects()
        let sklep = try XCTUnwrap(stored.first { $0.name == "sklep" })
        let blog = try XCTUnwrap(stored.first { $0.name == "blog" })
        for project in [sklep, blog] {
            let selection = try await service.selection(for: .project(project.id))
            XCTAssertEqual(selection.skillIDs, ["notes"], "startowy wybór kopiuje się do każdego projektu")
            XCTAssertEqual(selection.serverIDs.count, 1, "root-add przenosi też --servers")
            XCTAssertEqual(Set(selection.tools), Set(Tool.allCases))
        }

        // Give blog its own server, then bulk-clear only skills: blog must keep beta, not inherit alpha.
        _ = try await run(["project", "set", "blog", "--servers", "beta"], service)
        _ = try await run(["project", "set", "sklep", "blog", "--skills", ""], service)
        let sklepAfter = try await service.selection(for: .project(sklep.id))
        let blogAfter = try await service.selection(for: .project(blog.id))
        XCTAssertTrue(sklepAfter.skillIDs.isEmpty)
        XCTAssertTrue(blogAfter.skillIDs.isEmpty)
        let servers = Dictionary(uniqueKeysWithValues: try await service.mcpConfiguration().servers.map { ($0.id, $0.name) })
        XCTAssertEqual(sklepAfter.serverIDs.compactMap { servers[$0] }, ["alpha"])
        XCTAssertEqual(blogAfter.serverIDs.compactMap { servers[$0] }, ["beta"], "edycja zbiorcza nie nadpisuje pól, których nie podano")
        // A name and a folder belong to one project.
        await XCTAssertThrowsErrorAsync(try await self.run(["project", "set", "sklep", "blog", "--name", "inny"], service))
    }

    /// The window's bulk edit ticks and unticks; `--add-…` and `--remove-…` are the same change from
    /// the terminal. Each project keeps the rest of its own choice. `root-add --gitignore` reaches
    /// every project it creates, like the box in `Dodaj wiele`.
    func testBulkAddAndRemoveKeepEachProjectsOwnChoice() async throws {
        let (service, root) = try library()
        for id in ["notes", "sklepowy", "blogowy"] { try await addSkill(id, root: root, service: service) }
        _ = try await run(["mcp", "server", "add", "alpha", "--url", "https://alpha.test/mcp"], service)
        let folder = root.appending(path: "praca")
        for name in ["sklep", "blog"] { try FileManager.default.createDirectory(at: folder.appending(path: name), withIntermediateDirectories: true) }
        _ = try await run(["project", "root-add", "praca", folder.path, "--skills", "notes", "--gitignore", "on", "--folders", "sklep,blog"], service)
        let added = try await service.storedProjects()
        XCTAssertTrue(added.allSatisfy { $0.manageGitignore == true }, "root-add --gitignore on trafia do każdego projektu")
        _ = try await run(["project", "set", "sklep", "--add-skills", "sklepowy"], service)
        _ = try await run(["project", "set", "blog", "--add-skills", "blogowy"], service)

        _ = try await run(["project", "set", "sklep", "blog", "--remove-skills", "notes", "--add-servers", "alpha"], service)
        let stored = try await service.storedProjects()
        let servers = try await service.mcpConfiguration().servers
        let alpha = try XCTUnwrap(servers.first).id
        for (name, own) in [("sklep", "sklepowy"), ("blog", "blogowy")] {
            let project = try XCTUnwrap(stored.first { $0.name == name })
            let selection = try await service.selection(for: .project(project.id))
            XCTAssertEqual(selection.skillIDs, [own], "\(name) zachowuje własny skill, traci tylko usunięty")
            XCTAssertEqual(selection.serverIDs, [alpha])
        }
        await XCTAssertThrowsErrorAsync(try await self.run(["project", "set", "sklep", "--add-skills", "notes", "--remove-skills", "notes"], service))
        await XCTAssertThrowsErrorAsync(try await self.run(["project", "set", "sklep", "blog", "--add-skills", "nieznany"], service))
        await XCTAssertThrowsErrorAsync(try await self.run(["project", "root-add", "inna", root.path, "--add-skills", "notes"], service))
    }

    /// `project set` changes only what it names, and an unknown value stops the whole command.
    func testProjectSetChangesOnlyWhatItNames() async throws {
        let (service, root) = try library()
        try await addSkill("alpha", root: root, service: service)
        try await addSkill("beta", root: root, service: service)
        let folder = root.appending(path: "app")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = try await run(["project", "add", "app", folder.path], service)
        _ = try await run(["project", "set", "app", "--skills", "alpha"], service)
        _ = try await run(["project", "set", "app", "--gitignore", "on"], service)

        let projectLoaded = try await service.storedProjects().first

        var project = try XCTUnwrap(projectLoaded)
        var selection = try await service.selection(for: .project(project.id))
        XCTAssertEqual(selection.skillIDs, ["alpha"])
        XCTAssertEqual(Set(selection.tools), Set(Tool.allCases))
        XCTAssertEqual(project.manageGitignore, true)

        // A typo stops the whole command.
        await XCTAssertThrowsErrorAsync(try await self.run(["project", "set", "app", "--skills", "nieznany", "--name", "inna"], service))
        await XCTAssertThrowsErrorAsync(try await self.run(["project", "set", "app", "--gitignore", "tak"], service))
        let projectReloaded = try await service.storedProjects().first
        project = try XCTUnwrap(projectReloaded)
        XCTAssertEqual(project.name, "app")

        _ = try await run(["project", "set", "app", "--name", "sklep", "--skills", "alpha,beta"], service)
        let renamed = try await service.storedProjects().first
        project = try XCTUnwrap(renamed)
        selection = try await service.selection(for: .project(project.id))
        XCTAssertEqual(project.name, "sklep")
        XCTAssertEqual(selection.skillIDs, ["alpha", "beta"])
    }

    func testFolderIdentityChangesWithoutTouchingProjects() async throws {
        let (service, root) = try library()
        try await addSkill("notes", root: root, service: service)
        let folder = root.appending(path: "praca")
        try FileManager.default.createDirectory(at: folder.appending(path: "sklep"), withIntermediateDirectories: true)
        _ = try await run(["project", "root-add", "praca", folder.path, "--skills", "notes", "--folders", "sklep"], service)
        let listed = try await service.listProjects()
        let project = try XCTUnwrap(listed.first)

        _ = try await run(["project", "root-set", "praca", "--watch", "off", "--name", "firma"], service)
        let folderRootLoaded = try await service.projectRoots().first
        let folderRoot = try XCTUnwrap(folderRootLoaded)
        XCTAssertEqual(folderRoot.name, "firma")
        XCTAssertFalse(folderRoot.watchesNewFolders)
        let after = try await service.selection(for: .project(project.id))
        XCTAssertEqual(after.skillIDs, ["notes"], "zmiana nazwy folderu nie rusza wyboru projektu")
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

    /// The window's bulk delete for servers, documents and plugins: several names in one command,
    /// one save, and a name that does not exist removes nothing at all.
    func testBulkDeleteOfServersDocumentsAndPlugins() async throws {
        let (service, root) = try library()
        let projectURL = root.appending(path: "app")
        try FileManager.default.createDirectory(at: projectURL, withIntermediateDirectories: true)
        for name in ["alpha", "beta", "gamma"] { _ = try await run(["mcp", "server", "add", name, "--url", "https://\(name).test/mcp"], service) }
        for id in ["one", "two", "three"] { _ = try await run(["docs", "new", id], service) }
        for name in ["seo", "lint", "keep"] { _ = try await run(["plugin", "add", name, "\(name)@vendor"], service) }
        let project = try await service.addProject(name: "app", path: projectURL.path, tools: [.claude])
        _ = try await run(["project", "set", "app", "--servers", "alpha,gamma", "--plugins", "seo,keep"], service)

        await XCTAssertThrowsErrorAsync(try await self.run(["mcp", "server", "remove", "alpha", "nieistniejacy"], service))
        await XCTAssertThrowsErrorAsync(try await self.run(["docs", "delete", "one", "nieistniejacy"], service))
        await XCTAssertThrowsErrorAsync(try await self.run(["plugin", "remove", "seo", "nieistniejacy"], service))
        let untouchedServers = try await service.mcpConfiguration().servers.count
        let untouchedDocs = try await service.docsConfiguration().docs.count
        let untouchedPlugins = try await service.libraryClaudePlugins().count
        XCTAssertEqual([untouchedServers, untouchedDocs, untouchedPlugins], [3, 3, 3], "nieznana nazwa nie usuwa części zaznaczenia")

        _ = try await run(["mcp", "server", "remove", "alpha", "beta"], service)
        _ = try await run(["docs", "delete", "one", "two"], service)
        _ = try await run(["plugin", "remove", "seo", "lint"], service)
        let servers = try await service.mcpConfiguration().servers
        let docs = try await service.docsConfiguration().docs.map(\.id)
        let plugins = try await service.libraryClaudePlugins()
        XCTAssertEqual(servers.map(\.name), ["gamma"])
        XCTAssertEqual(docs, ["three"])
        XCTAssertEqual(plugins.map(\.name), ["keep"])
        let selection = try await service.selection(for: .project(project.id))
        XCTAssertEqual(selection.serverIDs, servers.map(\.id), "usunięty serwer znika z wyboru projektu")
        XCTAssertEqual(selection.claudePluginIDs, plugins.map(\.id), "usunięty plugin znika z wyboru projektu")
    }

    /// The window's „Aktualizuj zainstalowane”. With nothing installed there is nothing to run, so
    /// the command must not need Claude Code at all — `refresh` keeps working on a Mac without it.
    func testPluginUpdateFromTheTerminal() async throws {
        let (service, _) = try library()
        _ = try await run(["plugin", "add", "seo", "seo@vendor"], service)
        let lines = try await run(["plugin", "update", "seo"], service)
        XCTAssertEqual(lines, ["Żaden wybrany plugin nie jest zainstalowany w projektach"])
        await XCTAssertThrowsErrorAsync(try await self.run(["plugin", "update", "nieistniejacy"], service))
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
        for word in ["project", "root-set", "server", "--servers", "compdef _agentbox agentbox"] {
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
        let args = ["sync", "global", "--skills", "notes"]

        do {
            _ = try await AgentboxCommand.run(args, service: service, home: home, environment: ["SKILLBOX_HOME": root.path])
            XCTFail("sync global przy SKILLBOX_HOME musi odmówić")
        } catch { XCTAssertTrue(error.localizedDescription.contains("SKILLBOX_HOME"), error.localizedDescription) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: home.appending(path: ".claude").path), "nic nie trafiło do katalogu użytkownika")
        let untouched = try await service.selection(for: .global)
        XCTAssertEqual(untouched.skillIDs, [], "odmowa nie zapisuje też wyboru")

        let preview = try await AgentboxCommand.run(args + ["--dry-run"], service: service, home: home, environment: ["SKILLBOX_HOME": root.path])
        XCTAssertTrue(preview.contains { $0.hasPrefix("claude: +1") }, "podgląd nadal działa: \(preview)")

        _ = try await AgentboxCommand.run(args, service: service, home: home, environment: [:])
        XCTAssertTrue(FileManager.default.fileExists(atPath: home.appending(path: ".claude/skills/notes/SKILL.md").path))
    }

    /// `Eksport i import` in `Ustawienia`: the same file from the terminal, with the same rule that
    /// what the library already has is replaced only when asked.
    func testExportAndImportMatchTheWindow() async throws {
        let (service, root) = try library()
        try await addSkill("notes", root: root, service: service)
        _ = try await run(["mcp", "server", "add", "alpha", "--url", "https://alpha.test/mcp"], service)
        let file = root.appending(path: "eksport.zip")
        // The file carries tokens, so nothing is exported without being asked for.
        await XCTAssertThrowsErrorAsync(try await self.run(["export", file.path], service))
        _ = try await run(["export", file.path, "--all"], service)
        await XCTAssertThrowsErrorAsync(try await self.run(["export", file.path, "--all"], service))

        let (target, _) = try library()
        let preview = try await run(["import", file.path, "--dry-run"], target)
        XCTAssertEqual(preview, ["Podgląd importu — nic nie zapisano:", "+ skill notes", "+ serwer MCP alpha"])
        let empty = try await target.listSkills()
        XCTAssertTrue(empty.isEmpty)
        _ = try await run(["import", file.path, "--skills", "notes"], target)
        let skills = try await target.listSkills()
        XCTAssertEqual(skills.map(\.id), ["notes"])
        let servers = try await target.mcpConfiguration().servers
        XCTAssertTrue(servers.isEmpty, "--skills ogranicza import do wskazanych")
        let again = try await run(["import", file.path], target)
        XCTAssertTrue(again.contains("= skill notes (już jest w bibliotece — pominięto, --replace zastępuje)"))
        XCTAssertTrue(again.contains("+ serwer MCP alpha"))
        let replaced = try await run(["import", file.path, "--replace"], target)
        XCTAssertEqual(Set(replaced), ["~ skill notes (zastąpiony)", "~ serwer MCP alpha (zastąpiony)"])
    }

    /// The window's new actions reach the terminal: the update review's audit tick and overwrite,
    /// `Sprawdź serwery` live and its acceptance, and the quality remarks behind the table's badge.
    func testNewWindowActionsHaveTheirOptionsInTheCLI() throws {
        for args in [["update", "--all", "--overwrite", "--accept-audit"], ["mcp", "check", "--live", "--accept-tools", "--json"], ["lint", "notes", "--json"]] {
            XCTAssertNoThrow(try AgentboxCommand.rejectUnknownOptions(in: args), args.joined(separator: " "))
        }
        XCTAssertTrue(AgentboxCommand.zshCompletion().contains("'lint'"))
    }
}
