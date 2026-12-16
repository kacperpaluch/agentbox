import XCTest
@testable import SkillboxCore

/// `Eksport i import`: a chosen part of one library carried to another in one file.
final class LibraryTransferTests: AgentboxTestCase {
    private let fm = FileManager.default

    private func temporary() throws -> URL {
        let root = fm.temporaryDirectory.appending(path: "agentbox-transfer-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func addSkill(_ id: String, text: String, to service: SkillboxService, root: URL) async throws {
        let source = root.appending(path: "source-\(UUID().uuidString)/\(id)")
        try fm.createDirectory(at: source.appending(path: "scripts"), withIntermediateDirectories: true)
        try text.write(to: source.appending(path: "SKILL.md"), atomically: true, encoding: .utf8)
        try "echo \(id)".write(to: source.appending(path: "scripts/run.sh"), atomically: true, encoding: .utf8)
        try await service.addLocal(path: source.path)
    }

    /// A library with one of everything, plus things that must stay behind.
    private func sourceLibrary(_ root: URL) async throws -> SkillboxService {
        let service = try SkillboxService(root: root.appending(path: "a"))
        try await addSkill("notes", text: "notatki", to: service, root: root)
        try await addSkill("zostaje", text: "nie eksportuj", to: service, root: root)
        try await service.setTags(skillID: "notes", tags: ["praca"])
        _ = try await service.importMCPJSON(#"{"mcpServers":{"gh":{"url":"https://gh.test/mcp","headers":{"Authorization":"Bearer dummy-secret"}},"inny":{"command":"npx","args":["inny"]}}}"#)
        var mcp = try await service.mcpConfiguration()
        let index = try XCTUnwrap(mcp.servers.firstIndex { $0.name == "gh" })
        mcp.servers[index].tags = ["git"]
        mcp.servers[index].enabled = false
        try await service.store.save(mcp)
        try await service.createDoc(id: "reguly", name: "Reguły", tags: ["praca"], content: "# Reguły\n")
        try await service.addLibraryClaudePlugin(ClaudePluginDefinition(name: "Narzędzia", marketplace: "market", plugin: "tools@market"))
        _ = try await service.saveHook(HookDefinition(name: "formatuj", event: "PostToolUse", matcher: "Edit|Write", command: "swift-format -i .", timeout: 30, tools: [.claude]))
        return service
    }

    func testRoundTripCarriesOnlyTheChosenItemsWithTheirTagsAndValues() async throws {
        let root = try temporary()
        let source = try await sourceLibrary(root)
        let file = root.appending(path: "eksport.zip")
        try await source.exportLibrary(LibraryTransferSelection(skills: ["notes"], servers: ["gh"], docs: ["reguly"], plugins: ["Narzędzia"], hooks: ["formatuj"]), to: file, applicationVersion: "test")
        let mode = try XCTUnwrap(fm.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber).intValue
        XCTAssertEqual(mode & 0o777, 0o600, "plik z tokenami czyta tylko właściciel")

        let target = try SkillboxService(root: root.appending(path: "b"))
        let contents = try await target.inspectLibraryExport(at: file)
        XCTAssertEqual(Set(contents.items.map(\.id)), ["skill/notes", "server/gh", "doc/reguly", "plugin/Narzędzia", "hook/formatuj"])
        XCTAssertFalse(contents.items.contains { $0.exists })

        let result = try await target.importLibrary(from: file)
        XCTAssertEqual(result.added.count, 5)
        let skills = try await target.listSkills()
        XCTAssertEqual(skills.map(\.id), ["notes"])
        XCTAssertEqual(skills.first?.tags, ["praca"])
        let library = root.appending(path: "b/skills/notes")
        XCTAssertEqual(skills.first?.source.location, library.path, "skill lokalny wskazuje na nową bibliotekę, nie na folder z tamtego komputera")
        XCTAssertEqual(try String(contentsOf: library.appending(path: "scripts/run.sh"), encoding: .utf8), "echo notes")
        let markdown = try await target.skillMarkdown(skillID: "notes")
        XCTAssertEqual(markdown, "notatki")

        let importedServers = try await target.mcpConfiguration().servers
        let server = try XCTUnwrap(importedServers.first)
        XCTAssertEqual(server.name, "gh")
        XCTAssertEqual(server.tags, ["git"])
        XCTAssertFalse(server.enabled)
        let exported = try await target.exportMCPServerJSON(server.id)
        XCTAssertTrue(exported.contains("Bearer dummy-secret"), "wartość MCP przechodzi w pliku")
        let docs = try await target.docsConfiguration().docs
        XCTAssertEqual(docs.map(\.content), ["# Reguły\n"])
        XCTAssertEqual(docs.first?.tags, ["praca"])
        let plugins = try await target.libraryClaudePlugins()
        XCTAssertEqual(plugins.map(\.plugin), ["tools@market"])
        let hooks = try await target.libraryHooks()
        XCTAssertEqual(hooks.map { [$0.event, $0.matcher, $0.command] }, [["PostToolUse", "Edit|Write", "swift-format -i ."]])
        XCTAssertEqual(hooks.first?.timeout, 30)
        XCTAssertEqual(hooks.first?.tools, [.claude])
    }

    /// A hook replaced by an import keeps the library's id, so the projects that chose it keep it;
    /// a file from before hooks travelled still opens.
    func testReplacedHookKeepsItsAssignmentsAndOldFilesStillOpen() async throws {
        let root = try temporary()
        let source = try await sourceLibrary(root)
        let file = root.appending(path: "eksport.zip")
        try await source.exportLibrary(LibraryTransferSelection(hooks: ["formatuj"]), to: file, applicationVersion: "test")

        let target = try SkillboxService(root: root.appending(path: "b"))
        let mine = try await target.saveHook(HookDefinition(name: "Formatuj", event: "Stop", command: "echo moje"))
        let project = root.appending(path: "projekt")
        try fm.createDirectory(at: project, withIntermediateDirectories: true)
        _ = try await AgentboxCommand.run(["project", "add", "projekt", project.path], service: target)
        _ = try await AgentboxCommand.run(["project", "set", "projekt", "--hooks", "Formatuj"], service: target)

        let skipped = try await target.importLibrary(from: file)
        XCTAssertEqual(skipped.skipped.map(\.id), ["hook/formatuj"], "nazwa bez względu na wielkość liter to ten sam hook")
        let kept = try await target.libraryHooks()
        XCTAssertEqual(kept.map(\.command), ["echo moje"])

        _ = try await target.importLibrary(from: file, replacingExisting: true)
        let replaced = try await target.libraryHooks()
        XCTAssertEqual(replaced.map(\.id), [mine.id])
        XCTAssertEqual(replaced.map(\.command), ["swift-format -i ."])
        let usage = try await target.usage(ofHook: mine.id)
        XCTAssertEqual(usage.projects, ["projekt"])

        let old = #"{"formatVersion":1,"createdAt":"2026-12-01T00:00:00Z","applicationVersion":"0.59.1","skills":[],"servers":[],"docs":[],"plugins":[]}"#
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        XCTAssertNil(try decoder.decode(LibraryExportPackage.self, from: Data(old.utf8)).hooks)
    }

    /// What the library already has is left alone unless replacing was asked for, and a replaced
    /// server keeps its identity, so the project that uses it keeps it.
    func testExistingItemsAreSkippedUnlessReplacedAndKeepTheirAssignments() async throws {
        let root = try temporary()
        let source = try await sourceLibrary(root)
        let file = root.appending(path: "eksport.zip")
        try await source.exportLibrary(LibraryTransferSelection(skills: ["notes"], servers: ["gh"]), to: file, applicationVersion: "test")

        let target = try SkillboxService(root: root.appending(path: "b"))
        try await addSkill("notes", text: "moja wersja", to: target, root: root)
        _ = try await target.importMCPJSON(#"{"mcpServers":{"gh":{"url":"https://stary.test/mcp"}}}"#)
        let project = root.appending(path: "projekt")
        try fm.createDirectory(at: project, withIntermediateDirectories: true)
        _ = try await AgentboxCommand.run(["project", "add", "projekt", project.path], service: target)
        _ = try await AgentboxCommand.run(["project", "set", "projekt", "--servers", "gh", "--skills", "notes"], service: target)
        let existingServers = try await target.mcpConfiguration().servers
        let serverID = try XCTUnwrap(existingServers.first?.id)

        let contents = try await target.inspectLibraryExport(at: file)
        XCTAssertTrue(contents.items.allSatisfy(\.exists))
        let skipped = try await target.importLibrary(from: file)
        XCTAssertEqual(skipped.skipped.count, 2)
        XCTAssertTrue(skipped.added.isEmpty && skipped.replaced.isEmpty)
        let kept = try await target.skillMarkdown(skillID: "notes")
        XCTAssertEqual(kept, "moja wersja")

        let replaced = try await target.importLibrary(from: file, replacingExisting: true)
        XCTAssertEqual(replaced.replaced.count, 2)
        let markdown = try await target.skillMarkdown(skillID: "notes")
        XCTAssertEqual(markdown, "notatki")
        let importedServers = try await target.mcpConfiguration().servers
        let server = try XCTUnwrap(importedServers.first)
        XCTAssertEqual(server.id, serverID)
        XCTAssertEqual(server.url, "https://gh.test/mcp")
        let projects = try await target.storedProjects()
        let stored = try XCTUnwrap(projects.first)
        let selection = try await target.selection(for: .project(stored.id))
        XCTAssertEqual(selection.serverIDs, [serverID], "projekt dalej używa zastąpionego serwera")
        XCTAssertEqual(selection.skillIDs, ["notes"])
    }

    func testDryRunAndUnknownNamesWriteNothing() async throws {
        let root = try temporary()
        let source = try await sourceLibrary(root)
        let file = root.appending(path: "eksport.zip")
        try await source.exportLibrary(LibraryTransferSelection(skills: ["notes"]), to: file, applicationVersion: "test")
        await XCTAssertThrowsErrorAsync(try await source.exportLibrary(LibraryTransferSelection(skills: ["brak"]), to: root.appending(path: "x.zip"), applicationVersion: "test"))
        XCTAssertFalse(fm.fileExists(atPath: root.appending(path: "x.zip").path))

        let target = try SkillboxService(root: root.appending(path: "b"))
        let preview = try await target.importLibrary(from: file, dryRun: true)
        XCTAssertEqual(preview.added.map(\.name), ["notes"])
        await XCTAssertThrowsErrorAsync(try await target.importLibrary(from: file, selection: LibraryTransferSelection(servers: ["gh"])))
        let skills = try await target.listSkills()
        XCTAssertTrue(skills.isEmpty)
        XCTAssertFalse(fm.fileExists(atPath: root.appending(path: "b/catalog.json").path))
    }

    /// An identifier from the file is input: one that would leave `skills/` refuses the whole file.
    func testFileWithUnsafeIdentifierIsRefusedAsAWhole() async throws {
        let root = try temporary()
        let source = try await sourceLibrary(root)
        let file = root.appending(path: "eksport.zip")
        try await source.exportLibrary(LibraryTransferSelection(skills: ["notes"], docs: ["reguly"]), to: file, applicationVersion: "test")
        let unpacked = root.appending(path: "rozpakowany")
        _ = try ProcessRunner.run("/usr/bin/ditto", ["-x", "-k", file.path, unpacked.path])
        let manifest = unpacked.appending(path: SkillboxService.exportPackageFile)
        let text = try String(contentsOf: manifest, encoding: .utf8).replacingOccurrences(of: "\"id\" : \"notes\"", with: "\"id\" : \"..\\/..\\/ofiara\"")
        try text.write(to: manifest, atomically: true, encoding: .utf8)
        let evil = root.appending(path: "zly.zip")
        _ = try ProcessRunner.run("/usr/bin/ditto", ["-c", "-k", unpacked.path, evil.path])

        let target = try SkillboxService(root: root.appending(path: "b"))
        await XCTAssertThrowsErrorAsync(try await target.importLibrary(from: evil))
        await XCTAssertThrowsErrorAsync(try await target.inspectLibraryExport(at: evil))
        let docs = try await target.docsConfiguration().docs
        XCTAssertTrue(docs.isEmpty, "poprawny dokument z tego samego pliku też nie wchodzi")
        XCTAssertFalse(fm.fileExists(atPath: root.appending(path: "ofiara").path))

        let notAnArchive = root.appending(path: "tekst.zip")
        try "to nie zip".write(to: notAnArchive, atomically: true, encoding: .utf8)
        await XCTAssertThrowsErrorAsync(try await target.inspectLibraryExport(at: notAnArchive))
    }

    /// A failure after the skill folders moved in puts the library back as it was.
    func testFailedImportLeavesTheLibraryAsItWas() async throws {
        let root = try temporary()
        let source = try await sourceLibrary(root)
        let file = root.appending(path: "eksport.zip")
        try await source.exportLibrary(LibraryTransferSelection(skills: ["notes"], servers: ["gh"]), to: file, applicationVersion: "test")
        let target = try SkillboxService(root: root.appending(path: "b"))
        try await addSkill("notes", text: "moja wersja", to: target, root: root)

        SkillboxService.injectedFailure = { if $0 == "commit" { throw SkillboxError.commandFailed("wymuszony błąd") } }
        defer { SkillboxService.injectedFailure = nil }
        await XCTAssertThrowsErrorAsync(try await target.importLibrary(from: file, replacingExisting: true))
        SkillboxService.injectedFailure = nil

        let markdown = try await target.skillMarkdown(skillID: "notes")
        XCTAssertEqual(markdown, "moja wersja")
        let servers = try await target.mcpConfiguration().servers
        XCTAssertTrue(servers.isEmpty)
    }

    /// A value kept in `mcp-secrets.json` by a pre-0.18 library travels inside the server.
    func testLegacySecretIsCarriedAsALocalValue() async throws {
        let root = try temporary()
        let service = try SkillboxService(root: root.appending(path: "a"))
        var mcp = MCPConfiguration()
        mcp.servers = [MCPServer(name: "stary", transport: .http, url: "https://stary.test/mcp", secretHeaders: ["Authorization": "konto"])]
        try await service.store.save(mcp)
        try await service.store.replaceSecrets(["konto": "dummy-secret"])
        let file = root.appending(path: "eksport.zip")
        try await service.exportLibrary(LibraryTransferSelection(servers: ["stary"]), to: file, applicationVersion: "test")

        let target = try SkillboxService(root: root.appending(path: "b"))
        try await target.importLibrary(from: file)
        let importedServers = try await target.mcpConfiguration().servers
        let server = try XCTUnwrap(importedServers.first)
        XCTAssertNil(server.secretHeaders)
        XCTAssertEqual(server.literalHeaders, ["Authorization": "Bearer dummy-secret"])
    }
}
