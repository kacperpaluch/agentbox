import XCTest
@testable import SkillboxCore

/// 0.51.0: work done in a project is never overwritten without a word, one blocked project does not
/// stop the others, and a project holds two copies of a skill instead of four.
final class Review051RegressionTests: AgentboxTestCase {
    private let fm = FileManager.default

    private struct Fixture {
        let service: SkillboxService
        let root: URL
        let url: URL
        let project: Project
        func path(_ relative: String) -> URL { url.appending(path: relative) }
        func text(_ relative: String) throws -> String { try String(contentsOf: path(relative), encoding: .utf8) }
        func exists(_ relative: String) -> Bool { FileManager.default.fileExists(atPath: path(relative).path) }
        func sync(overwriting: Bool = false) async throws { try await service.syncProjectTransaction(projectID: project.id, overwritingEdits: overwriting) }
        func state() async throws -> ProjectStatus.State? { try await service.projectStatuses().first { $0.projectID == project.id }?.state }
    }

    /// One project with skill `demo` and server `api`, already synchronized.
    private func fixture() async throws -> Fixture {
        let root = fm.temporaryDirectory.appending(path: UUID().uuidString)
        let url = root.appending(path: "p")
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        let service = try SkillboxService(root: root.appending(path: "data"))
        _ = try await service.createSkill(id: "demo", content: "v1")
        let server = MCPServer(name: "api", transport: .stdio, command: "npx", literalEnvironment: ["TOKEN": "dummy-secret"])
        try await service.saveMCPServer(server)
        let project = try await service.addProject(Project(name: "p", path: url.path), selection: AttachmentSelection(skillIDs: ["demo"], serverIDs: [server.id]))
        let made = Fixture(service: service, root: root, url: url, project: project)
        try await made.sync()
        return made
    }

    private func append(_ text: String, to file: URL) throws {
        try (try String(contentsOf: file, encoding: .utf8) + text).write(to: file, atomically: true, encoding: .utf8)
    }
    private func assertBlocked(_ f: Fixture, _ why: String, file: StaticString = #filePath, line: UInt = #line) async throws {
        await XCTAssertThrowsErrorAsync(try await f.sync(), file: file, line: line)
        guard case .blocked? = try await f.state() else { return XCTFail("\(why): stan projektu ma mówić o blokadzie", file: file, line: line) }
    }

    // MARK: Skills edited in the project

    func testEditedSkillStopsTheSyncUntilItIsAdoptedOrOverwritten() async throws {
        let f = try await fixture()
        let copy = f.path(".claude/skills/demo/SKILL.md")
        try append("POPRAWKA\n", to: copy)
        let mcpBefore = try f.text(".mcp.json")
        try await assertBlocked(f, "poprawka w projekcie")
        XCTAssertTrue(try f.text(".claude/skills/demo/SKILL.md").contains("POPRAWKA"))
        XCTAssertEqual(try f.text(".mcp.json"), mcpBefore)

        let preview = try await AgentboxCommand.run(["sync", "project", "p", "--dry-run"], service: f.service)
        XCTAssertTrue(preview.contains { $0.contains("zmieniony w projekcie: skill demo") }, "\(preview)")
        do { _ = try await AgentboxCommand.run(["sync", "all"], service: f.service); XCTFail("sync all nie może jej nadpisać") } catch is AgentboxCommand.PartialFailure {}
        do { _ = try await AgentboxCommand.run(["refresh"], service: f.service); XCTFail("refresh też nie") } catch is AgentboxCommand.PartialFailure {}
        XCTAssertTrue(try f.text(".claude/skills/demo/SKILL.md").contains("POPRAWKA"))

        _ = try await AgentboxCommand.run(["project", "adopt-changes", "p", "--yes"], service: f.service)
        try await f.sync()
        XCTAssertTrue(try f.text(".claude/skills/demo/SKILL.md").contains("POPRAWKA"))
        XCTAssertTrue(try f.text(".agents/skills/demo/SKILL.md").contains("POPRAWKA"), "przejęta zmiana trafia do drugiej kopii")

        try append("DO ODRZUCENIA\n", to: copy)
        _ = try await AgentboxCommand.run(["sync", "project", "p", "--overwrite"], service: f.service)
        XCTAssertFalse(try f.text(".claude/skills/demo/SKILL.md").contains("DO ODRZUCENIA"))
        let state = try await f.state()
        XCTAssertEqual(state, .synced)
    }

    /// Both sides moved, so adoption has no answer — which used to mean the project's edit was lost.
    func testEditIsKeptWhenTheLibraryChangedToo() async throws {
        let f = try await fixture()
        try append("W PROJEKCIE\n", to: f.path(".agents/skills/demo/SKILL.md"))
        try await f.service.saveSkillMarkdown(skillID: "demo", content: "v2")
        try await assertBlocked(f, "zmiana po obu stronach")
        XCTAssertTrue(try f.text(".agents/skills/demo/SKILL.md").contains("W PROJEKCIE"))
    }

    func testEditIsKeptWhenTheSkillIsUnpickedOrDeletedFromTheLibrary() async throws {
        let f = try await fixture()
        try append("W PROJEKCIE\n", to: f.path(".claude/skills/demo/SKILL.md"))
        try await f.service.configureProject(id: f.project.id, skillIDs: [], tags: [])
        try await assertBlocked(f, "odznaczony skill")
        try await f.service.deleteSkill(skillID: "demo")
        try await assertBlocked(f, "usunięty skill")
        XCTAssertTrue(try f.text(".claude/skills/demo/SKILL.md").contains("W PROJEKCIE"))
        try await f.sync(overwriting: true)
        XCTAssertFalse(f.exists(".claude/skills/demo"))
    }

    /// Only lost work blocks: a copy equal to the library, a missing one, a plain library update and
    /// what Python leaves behind all go through.
    func testNothingElseCountsAsAnEdit() async throws {
        let f = try await fixture()
        let cache = f.path(".claude/skills/demo/scripts/__pycache__")
        try await f.service.addSkillFiles(skillID: "demo", files: [try script(f.root)])
        try await f.sync()
        try fm.createDirectory(at: cache, withIntermediateDirectories: true)
        try "x".write(to: cache.appending(path: "a.pyc"), atomically: true, encoding: .utf8)
        var state = try await f.state()
        XCTAssertEqual(state, .synced, "__pycache__ nie jest zmianą")

        try await f.service.saveSkillMarkdown(skillID: "demo", content: "v2")
        try await f.sync()
        XCTAssertEqual(try f.text(".claude/skills/demo/SKILL.md"), "v2")

        try await f.service.saveSkillMarkdown(skillID: "demo", content: "v3")
        try "v3".write(to: f.path(".claude/skills/demo/SKILL.md"), atomically: true, encoding: .utf8)
        try fm.removeItem(at: f.path(".agents/skills/demo"))
        try await f.sync()
        state = try await f.state()
        XCTAssertEqual(state, .synced)
        XCTAssertEqual(try f.text(".agents/skills/demo/SKILL.md"), "v3")
    }
    private func script(_ root: URL) throws -> URL {
        let folder = root.appending(path: "scripts")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try "print(1)".write(to: folder.appending(path: "run.py"), atomically: true, encoding: .utf8)
        return folder
    }

    /// Changing the project's folder cleans the old one on the way, without asking anyone.
    func testMovingAProjectDoesNotTakeEditedCopiesAway() async throws {
        let f = try await fixture()
        let other = f.root.appending(path: "inny")
        try fm.createDirectory(at: other, withIntermediateDirectories: true)
        try append("W PROJEKCIE\n", to: f.path(".claude/skills/demo/SKILL.md"))
        await XCTAssertThrowsErrorAsync(try await f.service.updateProject(id: f.project.id, name: "p", path: other.path))
        XCTAssertTrue(try f.text(".claude/skills/demo/SKILL.md").contains("W PROJEKCIE"))
        let stored = try await f.service.storedProjects().first
        XCTAssertEqual(stored?.path, f.project.path)
        // An explicit cleanup is the user's decision and still removes them.
        try await f.service.unsyncProject(id: f.project.id)
        XCTAssertFalse(f.exists(".claude/skills/demo"))
    }

    // MARK: MCP entries edited in the project

    func testEditedMCPEntryStopsTheSyncInEveryClientsFile() async throws {
        let changes: [(String, (String) -> String)] = [
            (".mcp.json", { $0.replacingOccurrences(of: "npx", with: "bunx") }),
            ("opencode.json", { $0.replacingOccurrences(of: "npx", with: "bunx") }),
            (".codex/config.toml", { $0.replacingOccurrences(of: "npx", with: "bunx") }),
            (".vibe/config.toml", { $0.replacingOccurrences(of: "npx", with: "bunx") })
        ]
        for (file, change) in changes {
            let f = try await fixture()
            let edited = change(try f.text(file))
            try edited.write(to: f.path(file), atomically: true, encoding: .utf8)
            try await assertBlocked(f, file)
            await XCTAssertThrowsErrorAsync(try await f.service.syncMCP(projectID: f.project.id))
            XCTAssertEqual(try f.text(file), edited)
            let problem = try await f.service.previewProjectSync(projectID: f.project.id).editsProblem
            XCTAssertFalse(try XCTUnwrap(problem).contains("dummy-secret"), "komunikat nie cytuje wartości")
            try await f.sync(overwriting: true)
            XCTAssertTrue(try f.text(file).contains("npx"))
            let state = try await f.state()
            XCTAssertEqual(state, .synced, file)
        }
    }

    func testReformattingRemovingOrAddingEntriesIsNotAnMCPEdit() async throws {
        let f = try await fixture()
        let file = f.path(".mcp.json")
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        var servers = try XCTUnwrap(json["mcpServers"] as? [String: Any])
        servers["moj"] = ["command": "echo"]
        json["mcpServers"] = servers
        try JSONSerialization.data(withJSONObject: json).write(to: file)
        try await f.sync()
        XCTAssertTrue(try f.text(".mcp.json").contains("moj"))

        servers["api"] = nil
        json["mcpServers"] = servers
        try JSONSerialization.data(withJSONObject: json).write(to: file)
        try fm.removeItem(at: f.path(".codex/config.toml"))
        try await f.sync()
        XCTAssertTrue(try f.text(".mcp.json").contains("npx"))
        XCTAssertTrue(f.exists(".codex/config.toml"))
    }

    /// The same correction made in the library, or the server changed there, is an ordinary update.
    func testLibraryChangeToAServerIsNotAnEdit() async throws {
        let f = try await fixture()
        var server = try await f.service.mcpConfiguration().servers[0]
        server.command = "bunx"
        try await f.service.saveMCPServer(server)
        let edited = try f.text(".mcp.json").replacingOccurrences(of: "npx", with: "bunx")
        try edited.write(to: f.path(".mcp.json"), atomically: true, encoding: .utf8)
        try await f.sync()
        for file in [".mcp.json", ".codex/config.toml", "opencode.json", ".vibe/config.toml"] { XCTAssertTrue(try f.text(file).contains("bunx"), file) }
    }

    /// A project last written by 0.50.0 has no digests. A synchronization that has nothing else to
    /// write still records them, so the next edit is recognised.
    func testDigestsAreRecordedEvenWhenNothingElseChanges() async throws {
        let f = try await fixture()
        let digests = f.path(".skillbox/mcp-digests.json")
        try fm.removeItem(at: digests)
        try await f.sync()
        XCTAssertTrue(fm.fileExists(atPath: digests.path))
        XCTAssertEqual(try fm.attributesOfItem(atPath: digests.path)[.posixPermissions] as? Int, 0o600)
        XCTAssertFalse(try String(contentsOf: digests, encoding: .utf8).contains("dummy-secret"))
        try "{ uszkodzony".write(to: digests, atomically: true, encoding: .utf8)
        try await assertBlocked(f, "uszkodzone skróty to błąd, nie brak skrótów")
        try fm.removeItem(at: digests)
        try await f.service.unsyncProject(id: f.project.id)
        XCTAssertFalse(f.exists(".skillbox"))
    }

    // MARK: Two copies instead of four

    /// Moves the shared copy to where 0.50.0 wrote it, for the three clients that now share one.
    private func downgrade(_ f: Fixture) throws {
        for folder in [".codex/skills", ".opencode/skills", ".vibe/skills"] {
            try fm.createDirectory(at: f.path(folder), withIntermediateDirectories: true)
            for name in ["demo", ".skillbox.json"] { try fm.copyItem(at: f.path(".agents/skills/\(name)"), to: f.path("\(folder)/\(name)")) }
        }
        try fm.removeItem(at: f.path(".agents"))
    }

    func testSyncMovesOldCopiesToTheSharedFolderAndKeepsTheUsersOwn() async throws {
        let f = try await fixture()
        XCTAssertTrue(f.exists(".claude/skills/demo")); XCTAssertTrue(f.exists(".agents/skills/demo"))
        for old in [".codex/skills", ".opencode", ".vibe/skills"] { XCTAssertFalse(f.exists(old), old) }

        try downgrade(f)
        try fm.createDirectory(at: f.path(".codex/skills/moj"), withIntermediateDirectories: true)
        try "własny".write(to: f.path(".codex/skills/moj/SKILL.md"), atomically: true, encoding: .utf8)
        guard case .pending(let added, _, let removed)? = try await f.state() else { return XCTFail("oczekiwano zmian do synchronizacji") }
        XCTAssertEqual(added, 1); XCTAssertEqual(removed, 3)
        let found = try await f.service.adoptableSkills(projectID: f.project.id)
        XCTAssertEqual(found.map(\.suggestedID), ["moj"], "skill dopisany ręcznie w starym folderze nadal można przejąć")

        try await f.sync()
        XCTAssertTrue(f.exists(".agents/skills/demo/SKILL.md"))
        XCTAssertFalse(f.exists(".codex/skills/demo")); XCTAssertFalse(f.exists(".codex/skills/.skillbox.json"))
        XCTAssertEqual(try f.text(".codex/skills/moj/SKILL.md"), "własny")
        XCTAssertFalse(f.exists(".opencode"), "pusty folder po Agentboxie znika")
        XCTAssertTrue(f.exists(".vibe/config.toml")); XCTAssertFalse(f.exists(".vibe/skills"))
        let state = try await f.state()
        XCTAssertEqual(state, .synced)
    }

    func testEditInAnOldCopyIsNotLostByTheMove() async throws {
        let f = try await fixture()
        try downgrade(f)
        try append("W STAREJ KOPII\n", to: f.path(".codex/skills/demo/SKILL.md"))
        try await assertBlocked(f, "zmiana w starym folderze")
        XCTAssertFalse(f.exists(".agents"))
        _ = try await AgentboxCommand.run(["project", "adopt-changes", "p", "--yes"], service: f.service)
        try await f.sync()
        XCTAssertTrue(try f.text(".agents/skills/demo/SKILL.md").contains("W STAREJ KOPII"))
        XCTAssertFalse(f.exists(".codex/skills"))
    }

    /// The old folder linked to the one just written is the same folder: cleaning it would empty it.
    func testOldFolderLinkedToAnActiveOneIsNotCleaned() async throws {
        let f = try await fixture()
        try fm.createDirectory(at: f.path(".codex"), withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: f.path(".codex/skills").path, withDestinationPath: "../.claude/skills")
        try await f.sync()
        XCTAssertTrue(f.exists(".claude/skills/demo/SKILL.md"))
        try await f.service.saveSkillMarkdown(skillID: "demo", content: "v2")
        try await f.sync()
        XCTAssertEqual(try f.text(".claude/skills/demo/SKILL.md"), "v2")
        XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: f.path(".codex/skills").path), "../.claude/skills")
    }

    func testOldFolderOutsideTheProjectIsRefused() async throws {
        let f = try await fixture()
        let outside = f.root.appending(path: "obce")
        try fm.copyItem(at: f.path(".agents/skills"), to: outside)
        try fm.createDirectory(at: f.path(".codex"), withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: f.path(".codex/skills").path, withDestinationPath: outside.path)
        try await assertBlocked(f, "folder poza projektem")
        XCTAssertTrue(fm.fileExists(atPath: outside.appending(path: "demo/SKILL.md").path))
    }

    /// The folders do not exist before the first synchronization, and the project is reached through
    /// a link: neither makes them "outside the project".
    func testProjectReachedThroughALinkIsSynchronized() async throws {
        let root = URL(fileURLWithPath: "/private/tmp").appending(path: UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root.appending(path: "prawdziwy"), withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: root.appending(path: "link").path, withDestinationPath: "prawdziwy")
        for path in ["prawdziwy", "link"] {
            let service = try SkillboxService(root: root.appending(path: "data-\(path)"))
            _ = try await service.createSkill(id: path, content: "v1")
            let project = try await service.addProject(Project(name: "p", path: root.appending(path: path).path), selection: AttachmentSelection(skillIDs: [path]))
            try await service.syncProjectTransaction(projectID: project.id)
            XCTAssertTrue(fm.fileExists(atPath: root.appending(path: "prawdziwy/.agents/skills/\(path)/SKILL.md").path))
            try await service.unsyncProject(id: project.id)
        }
    }

    func testDanglingSkillsLinkIsRefused() async throws {
        let f = try await fixture()
        try fm.removeItem(at: f.path(".agents"))
        let outside = f.root.appending(path: "nie-ma")
        try fm.createSymbolicLink(atPath: f.path(".agents").path, withDestinationPath: outside.path)
        try await assertBlocked(f, "dowiązanie donikąd")
        XCTAssertFalse(fm.fileExists(atPath: outside.path))
    }

    func testFailedMoveRestoresTheOldCopies() async throws {
        let f = try await fixture()
        try downgrade(f)
        try fm.createDirectory(at: f.path(".agents"), withIntermediateDirectories: true)
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: f.path(".agents").path)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: f.path(".agents").path) }
        await XCTAssertThrowsErrorAsync(try await f.sync())
        for folder in [".claude/skills", ".codex/skills", ".opencode/skills", ".vibe/skills"] { XCTAssertTrue(f.exists("\(folder)/demo/SKILL.md"), folder) }
    }

    /// Asked of Git itself: a repository ignoring the other skill folders must not end up offering
    /// the shared one to `git add -A`; one that shares its skills keeps doing so.
    func testSharedFolderFollowsWhatTheRepositoryIgnores() async throws {
        func git(_ arguments: [String], _ url: URL) throws -> String { try ProcessRunner.run("/usr/bin/git", ["-C", url.path] + arguments) }
        for (ignore, nested, hidden) in [(".claude/\n.codex/\n", false, true), (".vibe/\n", false, true), (".claude/\n", true, true), ("node_modules/\n", false, false)] {
            let f = try await fixture()
            let repository = nested ? f.root : f.url
            _ = try git(["init", "-q"], repository)
            try ignore.write(to: f.path(".gitignore"), atomically: true, encoding: .utf8)
            for _ in 0..<2 { try await f.sync() }
            let untracked = try git(["ls-files", "--others", "--exclude-standard", "--", ".agents"], f.url)
            XCTAssertEqual(untracked.isEmpty, hidden, "\(ignore) \(nested): \(untracked)")
            let exclude = try String(contentsOf: repository.appending(path: ".git/info/exclude"), encoding: .utf8)
            XCTAssertEqual(exclude.components(separatedBy: ".agents/skills/").count - 1, hidden ? 1 : 0, "wpis jest jeden")
        }
    }

    func testUnsyncRemovesOldAndNewCopies() async throws {
        let f = try await fixture()
        try downgrade(f)
        try await f.service.unsyncProject(id: f.project.id)
        for folder in [".claude", ".agents", ".codex", ".opencode", ".vibe", ".mcp.json", "opencode.json", ".skillbox"] { XCTAssertFalse(f.exists(folder), folder) }
    }

    // MARK: Files of a client that was switched off

    func testCleaningTakesOnlyWhatNoEnabledClientUses() async throws {
        let f = try await fixture()
        let claude = try f.text(".mcp.json")
        let lines = try await AgentboxCommand.run(["tools", "set", "claude,opencode", "--clean"], service: f.service)
        XCTAssertTrue(lines.contains { $0.hasPrefix("Usunięto z p") }, "\(lines)")
        XCTAssertFalse(f.exists(".codex")); XCTAssertFalse(f.exists(".vibe"))
        XCTAssertTrue(f.exists(".agents/skills/demo"), "OpenCode nadal czyta wspólny folder")
        XCTAssertEqual(try f.text(".mcp.json"), claude); XCTAssertTrue(f.exists("opencode.json"))
        var state = try await f.state()
        XCTAssertEqual(state, .synced)

        _ = try await AgentboxCommand.run(["tools", "set", "claude"], service: f.service)
        XCTAssertTrue(f.exists("opencode.json"), "samo wyłączenie nie rusza plików")
        _ = try await AgentboxCommand.run(["tools", "--clean"], service: f.service)
        XCTAssertFalse(f.exists("opencode.json")); XCTAssertFalse(f.exists(".agents"))
        XCTAssertTrue(f.exists(".claude/skills/demo"))
        let again = try await AgentboxCommand.run(["tools", "--clean"], service: f.service)
        XCTAssertTrue(again.contains("Projekty nie mają plików wyłączonych narzędzi"))

        _ = try await AgentboxCommand.run(["tools", "set", "claude,codex,opencode,vibe"], service: f.service)
        try await f.sync()
        XCTAssertTrue(f.exists(".codex/config.toml"))
        state = try await f.state()
        XCTAssertEqual(state, .synced)
    }

    func testCleaningKeepsEditedFilesAndReportsTheProject() async throws {
        let f = try await fixture()
        try append("W PROJEKCIE\n", to: f.path(".agents/skills/demo/SKILL.md"))
        do { _ = try await AgentboxCommand.run(["tools", "set", "claude", "--clean"], service: f.service); XCTFail("oczekiwano częściowego błędu") }
        catch let partial as AgentboxCommand.PartialFailure { XCTAssertTrue(partial.lines.contains { $0.hasPrefix("✗ p") }, "\(partial.lines)") }
        XCTAssertTrue(try f.text(".agents/skills/demo/SKILL.md").contains("W PROJEKCIE"))
        XCTAssertTrue(f.exists(".codex/config.toml"), "projekt jest jedną transakcją")
    }

    // MARK: CLI

    func testAssignCommandsAreGone() async throws {
        let f = try await fixture()
        for group in ["docs", "mcp", "plugin"] {
            do { _ = try await AgentboxCommand.run([group, "assign", "p"], service: f.service); XCTFail("\(group) assign") }
            catch is AgentboxCommand.UsageError {}
        }
        let selection = try await f.service.storedSelection(id: f.project.id)
        XCTAssertEqual(selection.serverIDs.count, 1)
    }

    func testShownDocumentGoesBackUnchanged() async throws {
        let f = try await fixture()
        let content = "# Zasady\n\n- jedna\n"
        _ = try await f.service.createDoc(id: "zasady", content: content)
        let shown = try await AgentboxCommand.run(["docs", "show", "zasady"], service: f.service)
        let file = f.root.appending(path: "doc.md")
        try shown.map { $0 + "\n" }.joined().write(to: file, atomically: true, encoding: .utf8)
        _ = try await AgentboxCommand.run(["docs", "edit", "zasady", "--file", file.path], service: f.service)
        let stored = try await f.service.docsConfiguration().docs.first
        XCTAssertEqual(stored?.content, content)
        await XCTAssertThrowsErrorAsync(try await AgentboxCommand.run(["docs", "show", "brak"], service: f.service))
    }

    func testNamedBackupIsListedRestoredAndNotPushedOutByAutomaticOnes() async throws {
        let f = try await fixture()
        _ = try await AgentboxCommand.run(["backup", "create", "--name", "przed porządkami"], service: f.service)
        for _ in 0..<16 { _ = try await f.service.createFullBackup(applicationVersion: "test") }
        let all = try await f.service.fullBackups()
        XCTAssertEqual(all.count { $0.label == nil }, 14)
        let named = try XCTUnwrap(all.first { $0.label != nil })
        XCTAssertEqual(named.label, "przed porządkami")
        XCTAssertTrue(named.name.hasSuffix("-przed-porządkami"))
        let listed = try await AgentboxCommand.run(["backup", "list"], service: f.service)
        XCTAssertTrue(listed.contains { $0.contains("\tprzed porządkami\t") }, "\(listed)")
        try await f.service.deleteSkill(skillID: "demo")
        _ = try await AgentboxCommand.run(["backup", "restore", named.name, "--yes"], service: f.service)
        let skills = try await f.service.listSkills()
        XCTAssertEqual(skills.map(\.id), ["demo"])
        for bad in ["../ucieczka", "a/b", "", ".ukryty", String(repeating: "a", count: 61)] {
            await XCTAssertThrowsErrorAsync(try await f.service.createFullBackup(applicationVersion: "test", label: bad))
        }
    }

    /// A backup made before names existed still reads.
    func testBackupMetadataWithoutALabelDecodes() throws {
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let metadata = try decoder.decode(FullBackupMetadata.self, from: Data(#"{"formatVersion":1,"createdAt":"2026-11-01T00:00:00Z","applicationVersion":"0.50.0"}"#.utf8))
        XCTAssertNil(metadata.label)
    }
}
