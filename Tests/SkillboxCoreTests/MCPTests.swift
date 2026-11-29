import XCTest
@testable import SkillboxCore

final class MCPTests: AgentboxTestCase {
    func testDuplicateMCPServerCreatesIndependentFullConfiguration() {
        let server = MCPServer(
            name: "actual-budget",
            transport: .http,
            url: "https://actual.example/mcp",
            headers: ["X-Token": "ACTUAL_TOKEN"],
            enabled: false,
            literalEnvironment: ["REGION": "home"],
            literalHeaders: ["Authorization": "Bearer dummy-secret"],
            tags: ["finance"]
        )

        let copy = server.duplicated(name: "actual-budget-tailscale")

        XCTAssertNotEqual(copy.id, server.id)
        XCTAssertEqual(copy.name, "actual-budget-tailscale")
        XCTAssertEqual(copy.transport, server.transport)
        XCTAssertEqual(copy.url, server.url)
        XCTAssertEqual(copy.headers, server.headers)
        XCTAssertEqual(copy.literalEnvironment, server.literalEnvironment)
        XCTAssertEqual(copy.literalHeaders, server.literalHeaders)
        XCTAssertEqual(copy.enabled, server.enabled)
        XCTAssertEqual(copy.tags, server.tags)
    }

    func testDuplicateMCPServerPersistsAnExactCopyUnderNewName() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let service = try SkillboxService(root: root)
        let server = MCPServer(name: "actual-budget", transport: .http, url: "https://actual.example/mcp", headers: ["X-Token": "ACTUAL_TOKEN"], enabled: false, literalEnvironment: ["REGION": "home"], literalHeaders: ["Authorization": "Bearer dummy-secret"], secretEnvironment: ["LEGACY_TOKEN": "actual-token"], secretHeaders: ["X-Legacy": "actual-header"], tags: ["finance"])
        try await service.saveMCPServer(server)

        let copy = try await service.duplicateMCPServer(id: server.id, name: "actual-budget-tailscale")
        let configuration = try await service.mcpConfiguration()
        let stored = try XCTUnwrap(configuration.servers.first { $0.id == copy.id })

        XCTAssertNotEqual(stored.id, server.id)
        XCTAssertEqual(stored.name, "actual-budget-tailscale")
        XCTAssertEqual(stored.transport, server.transport)
        XCTAssertEqual(stored.command, server.command)
        XCTAssertEqual(stored.arguments, server.arguments)
        XCTAssertEqual(stored.url, server.url)
        XCTAssertEqual(stored.environment, server.environment)
        XCTAssertEqual(stored.headers, server.headers)
        XCTAssertEqual(stored.literalEnvironment, server.literalEnvironment)
        XCTAssertEqual(stored.literalHeaders, server.literalHeaders)
        XCTAssertEqual(stored.secretEnvironment, server.secretEnvironment)
        XCTAssertEqual(stored.secretHeaders, server.secretHeaders)
        XCTAssertEqual(stored.enabled, server.enabled)
        XCTAssertEqual(stored.tags, server.tags)
    }

    func testImportsSingleServerDefinitionWithoutMistakingEnvironmentForServer() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let service = try SkillboxService(root: root)
        let json = #"{"args":["--from","mcp-portainer~=2.45.0","mcp-portainer"],"command":"uvx","env":{"PORTAINER_URL":"https://twoj-portainer.pl","PORTAINER_API_KEY":"ptr_dummy-secret"}}"#

        let analyzed = try await service.analyzeMCPJSON(json)
        XCTAssertTrue(analyzed.isSingleServerInput)
        XCTAssertEqual(analyzed.servers.map(\.name), ["mcp-portainer"])
        XCTAssertEqual(analyzed.servers.first?.command, "uvx")
        XCTAssertEqual(analyzed.servers.first?.arguments, ["--from", "mcp-portainer~=2.45.0", "mcp-portainer"])
        XCTAssertEqual(analyzed.servers.first?.literalEnvironment?["PORTAINER_URL"], "https://twoj-portainer.pl")
        XCTAssertEqual(analyzed.servers.first?.literalEnvironment?["PORTAINER_API_KEY"], "ptr_dummy-secret")

        let imported = try await service.importMCPJSON(json, singleServerName: "portainer")
        XCTAssertEqual(imported.servers.map(\.name), ["portainer"])
        let saved = try await service.mcpConfiguration()
        XCTAssertEqual(saved.servers.map(\.name), ["portainer"])
    }

    func testImportsSingleServerWithMacOSTypographicQuotes() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let service = try SkillboxService(root: root)
        let json = #"{“args”: [“-y”, “actual-mcp-server”, “--stdio”], “command”: “npx”, “env”: {“ACTUAL_SERVER_URL”: “http://example.test:5006”}}"#

        let analyzed = try await service.analyzeMCPJSON(json)

        XCTAssertTrue(analyzed.isSingleServerInput)
        XCTAssertEqual(analyzed.servers.map(\.name), ["actual-mcp-server"])
        XCTAssertEqual(analyzed.servers.first?.command, "npx")
        XCTAssertEqual(analyzed.servers.first?.literalEnvironment?["ACTUAL_SERVER_URL"], "http://example.test:5006")
    }

    func testOpenCodeUsesDirectMCPMapAndMixedEnvironmentValuesSurviveImport() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let projectURL = root.appending(path: "project")
        try FileManager.default.createDirectory(at: projectURL, withIntermediateDirectories: true)
        let service = try SkillboxService(root: root.appending(path: "data"))
        let imported = try await service.importMCPJSON(#"{"mixed":{"command":"npx","args":["-y","mixed"],"env":{"COUNT":3,"ENABLED":true}}}"#)
        XCTAssertEqual(imported.servers[0].literalEnvironment?["COUNT"], "3")
        XCTAssertEqual(imported.servers[0].literalEnvironment?["ENABLED"], "true")
        try await service.setEnabledTools([.opencode])
        let project = try await service.addProject(name: "open", path: projectURL.path, tools: [.opencode])
        try await service.setMCPServers(projectID: project.id, serverIDs: imported.servers.map(\.id), tags: [])
        let preview = try await service.previewMCP(projectID: project.id)[0]
        let object = try JSONSerialization.jsonObject(with: Data(preview.content.utf8)) as! [String: Any]
        let mcp = object["mcp"] as! [String: Any]
        XCTAssertNotNil(mcp["mixed"])
        XCTAssertNil(mcp["servers"])
    }
    /// Valid JSON of the wrong shape used to become empty settings and replace a working server.
    func testStructurallyWrongMCPImportIsRejectedWithItsPath() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let service = try SkillboxService(root: root.appending(path: "data"))
        let first = try await service.importMCPJSON(#"{"mcpServers":{"api":{"command":"npx","args":["-y","api"],"env":{"TOKEN":"dummy-secret"}}}}"#)
        let before = try Data(contentsOf: root.appending(path: "data/mcp.json"))
        let broken = [
            (#"{"mcpServers":{"api":{"command":"npx","args":"-y api"}}}"#, "mcpServers.api.args"),
            (#"{"mcpServers":{"api":{"command":"npx","args":["-y",3]}}}"#, "mcpServers.api.args[1]"),
            (#"{"mcpServers":{"api":{"command":["npx"]}}}"#, "mcpServers.api.command"),
            (#"{"mcpServers":{"api":{"command":"npx","env":["TOKEN"]}}}"#, "mcpServers.api.env"),
            (#"{"mcpServers":{"api":{"command":"npx","env":{"TOKEN":{"a":1}}}}}"#, "mcpServers.api.env.TOKEN"),
            (#"{"mcpServers":{"api":{"type":"http","url":"https://x.test","headers":"Bearer x"}}}"#, "mcpServers.api.headers"),
            (#"{"mcpServers":{"api":{"args":["x"]}}}"#, "mcpServers.api.command"),
            (#"{"mcpServers":{"api":"npx"}}"#, "mcpServers.api")
        ]
        for (json, path) in broken {
            do {
                _ = try await service.importMCPJSON(json)
                XCTFail("oczekiwano błędu dla \(path)")
            } catch {
                XCTAssertTrue(error.localizedDescription.contains(path), "\(path): \(error.localizedDescription)")
            }
        }
        XCTAssertEqual(try Data(contentsOf: root.appending(path: "data/mcp.json")), before, "nic nie zostało zapisane")

        let again = try await service.importMCPJSON(#"{"mcpServers":{"api":{"command":"uvx"}}}"#)
        let stored = try await service.mcpConfiguration().servers
        XCTAssertEqual(again.servers.map(\.id), stored.map(\.id), "wynik importu wskazuje zapisane obiekty")
        XCTAssertEqual(again.servers.first?.id, first.servers.first?.id)
    }

    /// The editor's two views share one draft: form → JSON → form keeps unsaved edits both ways.
    func testMCPEditorDraftSurvivesSwitchingViews() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let service = try SkillboxService(root: root.appending(path: "data"))
        let server = MCPServer(name: "api", transport: .stdio, command: "npx", arguments: ["-y", "api"])
        try await service.saveMCPServer(server)
        var draft = server
        draft.command = "uvx"
        let fields = [MCPManagedField(location: .environment, key: "TOKEN", value: "dummy-secret", classification: .literal),
                      MCPManagedField(location: .environment, key: "HOME_DIR", value: "${HOME}", classification: .literal)]

        let json = try await service.mcpServerDraftJSON(draft, fields: fields)
        XCTAssertTrue(json.contains("uvx"), "JSON pokazuje niezapisany formularz")
        XCTAssertTrue(json.contains("dummy-secret"))

        let edited = json.replacingOccurrences(of: "\"-y\"", with: "\"--quiet\"")
        let back = try await service.mcpServerDraft(fromJSON: edited, name: "api")
        XCTAssertEqual(back.server.command, "uvx")
        XCTAssertEqual(back.server.arguments, ["--quiet", "api"])
        XCTAssertEqual(Set(back.fields.map { "\($0.key)=\($0.value)" }), ["TOKEN=dummy-secret", "HOME_DIR=${HOME}"])
        let saved = try await service.mcpConfiguration().servers.first
        XCTAssertEqual(saved?.command, "npx", "przełączanie widoków niczego nie zapisuje")
    }

    func testGoldenMCPFilesForAllToolsWithEnvironmentAndSecret() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let projectURL = root.appending(path: "project")
        try FileManager.default.createDirectory(at: projectURL, withIntermediateDirectories: true)
        let service = try SkillboxService(root: root.appending(path: "data"))
        let json = #"{"local":{"command":"npx","args":["-y","pkg"],"env":{"TOKEN":"${TOKEN}"}},"remote":{"type":"http","url":"https://example.com/mcp","headers":{"Authorization":"Bearer dummy-secret"}}}"#
        let imported = try await service.importMCPJSON(json)
        // Vibe cannot forward `${TOKEN}` to a stdio server; it has its own golden test below.
        try await service.setEnabledTools([.claude, .codex, .opencode])
        let project = try await service.addProject(name: "golden", path: projectURL.path, tools: [.claude, .codex, .opencode])
        try await service.setMCPServers(projectID: project.id, serverIDs: imported.servers.map(\.id), tags: [])
        let previews = try await service.previewMCP(projectID: project.id)
        let fixtures: [Tool: String] = [.claude: "claude-mcp.json", .codex: "codex-mcp.toml", .opencode: "opencode-mcp.json"]
        for preview in previews {
            let expectedURL = try XCTUnwrap(Bundle.module.url(forResource: fixtures[preview.tool]!, withExtension: nil, subdirectory: "Fixtures"))
            let expected = try String(contentsOf: expectedURL, encoding: .utf8)
            XCTAssertEqual(preview.content.trimmingCharacters(in: .whitespacesAndNewlines), expected.trimmingCharacters(in: .whitespacesAndNewlines), "Niezgodny format \(preview.tool)")
        }
    }
    func testGoldenVibeConfigKeepsUserServersAndRefusesWhatVibeCannotExpress() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let projectURL = root.appending(path: "project")
        try FileManager.default.createDirectory(at: projectURL.appending(path: ".vibe"), withIntermediateDirectories: true)
        let config = projectURL.appending(path: ".vibe/config.toml")
        let own = "active_model = \"devstral\"\n\n[[mcp_servers]]\nname = \"mine\"\ntransport = \"stdio\"\ncommand = \"mine\""
        try own.write(to: config, atomically: true, encoding: .utf8)
        let service = try SkillboxService(root: root.appending(path: "data"))
        try await service.setEnabledTools([.vibe])
        let json = #"{"local":{"command":"npx","args":["-y","pkg"],"env":{"TOKEN":"dummy-secret"}},"remote":{"type":"http","url":"https://example.com/mcp","headers":{"Authorization":"Bearer ${API_TOKEN}","X-Team":"dummy-team"}}}"#
        let imported = try await service.importMCPJSON(json)
        let project = try await service.addProject(name: "vibe", path: projectURL.path, tools: [.vibe])
        try await service.setMCPServers(projectID: project.id, serverIDs: imported.servers.map(\.id), tags: [])
        let previews = try await service.previewMCP(projectID: project.id)
        let preview = try XCTUnwrap(previews.first)
        let expectedURL = try XCTUnwrap(Bundle.module.url(forResource: "vibe-mcp.toml", withExtension: nil, subdirectory: "Fixtures"))
        XCTAssertEqual(preview.content, own + "\n\n" + (try String(contentsOf: expectedURL, encoding: .utf8)))
        _ = try await service.syncMCP(projectID: project.id)

        // Nothing assigned any more: the user's own server and settings are all that is left.
        try await service.setMCPServers(projectID: project.id, serverIDs: [], tags: [])
        _ = try await service.syncMCP(projectID: project.id)
        XCTAssertEqual(try String(contentsOf: config, encoding: .utf8), own + "\n")

        // A server name the user already wrote is still a conflict: Agentbox does not overwrite it.
        try await service.saveMCPServer(MCPServer(name: "mine", transport: .stdio, command: "npx"))
        let storedServers = try await service.mcpConfiguration().servers
        let mineID = try XCTUnwrap(storedServers.first { $0.name == "mine" }?.id)
        try await service.setMCPServers(projectID: project.id, serverIDs: [mineID], tags: [])
        await XCTAssertThrowsErrorAsync(try await service.previewMCP(projectID: project.id))

        // A server Vibe cannot express is left out of Vibe, not written as something that would
        // silently start without its token — and it does not block the other clients either.
        for server in [MCPServer(name: "events", transport: .sse, url: "https://example.com/sse"),
                       MCPServer(name: "github", transport: .stdio, command: "npx", environment: ["GITHUB_TOKEN": "GITHUB_TOKEN"])] {
            try await service.saveMCPServer(server)
            let library = try await service.mcpConfiguration().servers
            let id = try XCTUnwrap(library.first { $0.name == server.name }?.id)
            try await service.setMCPServers(projectID: project.id, serverIDs: [id], tags: [])
            let preview = try await service.previewMCP(projectID: project.id).first { $0.tool == .vibe }
            XCTAssertEqual(preview?.content.trimmingCharacters(in: .whitespacesAndNewlines), own.trimmingCharacters(in: .whitespacesAndNewlines))
            XCTAssertFalse(preview?.content.contains(server.name) ?? true)
        }
        XCTAssertEqual(try String(contentsOf: config, encoding: .utf8), own + "\n", "nic nie zapisano")
    }

    func testVibeConflictDetectionSeesCommentedHeaderAndRefusesInlineArray() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let projectURL = root.appending(path: "project")
        try FileManager.default.createDirectory(at: projectURL.appending(path: ".vibe"), withIntermediateDirectories: true)
        let config = projectURL.appending(path: ".vibe/config.toml")
        let service = try SkillboxService(root: root.appending(path: "data"))
        try await service.setEnabledTools([.vibe])
        try await service.saveMCPServer(MCPServer(name: "api", transport: .stdio, command: "npx"))
        let project = try await service.addProject(name: "vibe", path: projectURL.path, tools: [.vibe])
        try await service.setMCPServers(projectID: project.id, serverIDs: try await service.mcpConfiguration().servers.map(\.id), tags: [])
        for own in ["[[mcp_servers]] # mój\nname = \"api\"\ntransport = \"stdio\"\ncommand = \"x\"\n",
                    "mcp_servers = [{ name = \"other\", transport = \"stdio\", command = \"x\" }]\n"] {
            try own.write(to: config, atomically: true, encoding: .utf8)
            await XCTAssertThrowsErrorAsync(try await service.previewMCP(projectID: project.id))
        }
        // A key of that name inside some table is not the server list.
        try "[agents.review]\nmcp_servers = [\"x\"]\n".write(to: config, atomically: true, encoding: .utf8)
        let previews = try await service.previewMCP(projectID: project.id)
        XCTAssertEqual(previews.first?.added, ["api"])
    }

    func testMCPApplyRollsBackEarlierFileWhenLaterWriteFails() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let first = root.appending(path: ".mcp.json")
        let blocker = root.appending(path: "blocker")
        try "original".write(to: first, atomically: true, encoding: .utf8)
        try "not a directory".write(to: blocker, atomically: true, encoding: .utf8)
        let previews = [
            MCPPreview(tool: .claude, file: first.path, content: "changed", added: [], removed: []),
            MCPPreview(tool: .opencode, file: blocker.appending(path: "opencode.json").path, content: "new", added: [], removed: [])
        ]
        XCTAssertThrowsError(try MCPRenderer.apply(previews: previews, project: root))
        XCTAssertEqual(try String(contentsOf: first, encoding: .utf8), "original")
    }
    func testAddMCPServerTagsMergesWithExistingAndNormalizesCase() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let service = try SkillboxService(root: root)
        let one = MCPServer(name: "one", transport: .http, url: "https://one.example", tags: ["seo"])
        let two = MCPServer(name: "two", transport: .http, url: "https://two.example")
        try await service.saveMCPServer(one); try await service.saveMCPServer(two)
        try await service.addMCPServerTags(serverIDs: [one.id, two.id], tags: ["Audit", "seo"])
        let servers = try await service.mcpConfiguration().servers
        XCTAssertEqual(servers.first { $0.id == one.id }?.tags?.sorted(), ["audit", "seo"])
        XCTAssertEqual(servers.first { $0.id == two.id }?.tags?.sorted(), ["audit", "seo"])
        await XCTAssertThrowsErrorAsync(try await service.addMCPServerTags(serverIDs: [UUID()], tags: ["x"]))
    }
    func testDuplicateProjectAndRenamedServerAreRejected() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let folder = root.appending(path: "project")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let service = try SkillboxService(root: root.appending(path: "data"))
        _ = try await service.addProject(name: "web", path: folder.path, tools: [.claude])
        do { _ = try await service.addProject(name: "WEB", path: folder.path, tools: [.codex]); XCTFail("Oczekiwano odrzucenia duplikatu") } catch {}
        let one = MCPServer(name: "one", transport: .http, url: "https://one.example")
        let two = MCPServer(name: "two", transport: .http, url: "https://two.example")
        try await service.saveMCPServer(one); try await service.saveMCPServer(two)
        var renamed = two; renamed.name = "one"
        do { try await service.saveMCPServer(renamed); XCTFail("Oczekiwano konfliktu nazwy") } catch {}
    }
    /// A JSONC file exists to carry comments. Rewriting the whole document through
    /// `JSONSerialization` deleted every one of them without a word — the user's own notes, gone on
    /// the first synchronization that touched an MCP server.
    func testSyncKeepsCommentsAndFormattingInOpencodeJSONC() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let projectURL = root.appending(path: "project")
        try FileManager.default.createDirectory(at: projectURL, withIntermediateDirectories: true)
        let original = "{\n  // wybrany model\n  \"model\": \"opus\",\n  \"theme\": \"dark\"\n}\n"
        let file = projectURL.appending(path: "opencode.jsonc")
        try original.write(to: file, atomically: true, encoding: .utf8)
        let service = try SkillboxService(root: root.appending(path: "data"))
        let project = try await service.addProject(name: "mcp", path: projectURL.path, tools: [.opencode])
        let server = MCPServer(name: "context7", transport: .stdio, command: "npx", arguments: ["-y", "context7"])
        try await service.saveMCPServer(server)
        try await service.setMCPServers(projectID: project.id, serverIDs: [server.id], tags: [])

        _ = try await service.syncMCP(projectID: project.id)
        let written = try String(contentsOf: file, encoding: .utf8)
        XCTAssertTrue(written.contains("// wybrany model"), "komentarz użytkownika zniknął: \(written)")
        XCTAssertTrue(written.contains("\"context7\""))
        XCTAssertTrue(written.contains("\"theme\": \"dark\""))

        try await service.setMCPServers(projectID: project.id, serverIDs: [], tags: [])
        _ = try await service.syncMCP(projectID: project.id)
        let cleaned = try String(contentsOf: file, encoding: .utf8)
        XCTAssertTrue(cleaned.contains("// wybrany model"), "komentarz zniknął przy usuwaniu serwera: \(cleaned)")
        XCTAssertFalse(cleaned.contains("context7"))
    }

    func testDirectMCPAssignmentPreviewAndThreeToolSync() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let projectURL = root.appending(path: "project")
        try FileManager.default.createDirectory(at: projectURL.appending(path: ".codex"), withIntermediateDirectories: true)
        try "{\"custom\":true}".write(to: projectURL.appending(path: ".mcp.json"), atomically: true, encoding: .utf8)
        try "{\n// existing user setting\n\"theme\": \"dark\",\n}".write(to: projectURL.appending(path: "opencode.jsonc"), atomically: true, encoding: .utf8)
        try "model = \"test\"\n".write(to: projectURL.appending(path: ".codex/config.toml"), atomically: true, encoding: .utf8)
        let service = try SkillboxService(root: root.appending(path: "data"))
        try await service.setEnabledTools([.claude, .codex, .opencode])
        let project = try await service.addProject(name: "mcp", path: projectURL.path, tools: [.claude, .codex, .opencode])
        let server = MCPServer(name: "context7", transport: .stdio, command: "npx", arguments: ["-y", "context7"], environment: ["CONTEXT7_TOKEN": "CONTEXT7_TOKEN"])
        try await service.saveMCPServer(server)
        try await service.setMCPServers(projectID: project.id, serverIDs: [server.id], tags: [])
        let previews = try await service.previewMCP(projectID: project.id)
        XCTAssertEqual(previews.count, 3)
        _ = try await service.syncMCP(projectID: project.id)
        let claude = try String(contentsOf: projectURL.appending(path: ".mcp.json"), encoding: .utf8)
        let codex = try String(contentsOf: projectURL.appending(path: ".codex/config.toml"), encoding: .utf8)
        let opencode = try String(contentsOf: projectURL.appending(path: "opencode.jsonc"), encoding: .utf8)
        XCTAssertTrue(claude.contains("context7") && claude.contains("custom"))
        XCTAssertTrue(codex.contains("[mcp_servers.context7]") && codex.contains("model = \"test\""))
        XCTAssertTrue(opencode.contains("context7") && opencode.contains("theme"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: projectURL.appending(path: ".skillbox/mcp-manifest.json").path))

        try await service.setMCPServers(projectID: project.id, serverIDs: [], tags: [])
        _ = try await service.syncMCP(projectID: project.id)
        let claudeAfterRemoval = try String(contentsOf: projectURL.appending(path: ".mcp.json"), encoding: .utf8)
        XCTAssertFalse(claudeAfterRemoval.contains("context7"))
        XCTAssertTrue(claudeAfterRemoval.contains("custom"))
    }
    func testMCPConflictDoesNotOverwriteManualServer() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let projectURL = root.appending(path: "project")
        try FileManager.default.createDirectory(at: projectURL, withIntermediateDirectories: true)
        let manual = "{\"mcpServers\":{\"context7\":{\"command\":\"manual\"}}}"
        try manual.write(to: projectURL.appending(path: ".mcp.json"), atomically: true, encoding: .utf8)
        let service = try SkillboxService(root: root.appending(path: "data"))
        let project = try await service.addProject(name: "conflict", path: projectURL.path, tools: [.claude])
        let server = MCPServer(name: "context7", transport: .stdio, command: "npx")
        try await service.saveMCPServer(server)
        try await service.setMCPServers(projectID: project.id, serverIDs: [server.id], tags: [])
        do { _ = try await service.previewMCP(projectID: project.id); XCTFail("Oczekiwano konfliktu") }
        catch let error as SkillboxError { XCTAssertTrue(error.localizedDescription.contains("Konflikt MCP")) }
        XCTAssertEqual(try String(contentsOf: projectURL.appending(path: ".mcp.json"), encoding: .utf8), manual)
    }
    func testImportKeepsLiteralValuesInLocalConfiguration() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let service = try SkillboxService(root: root)
        let json = #"{"custom":{"command":"tool","env":{"CREDENTIAL":"hidden-value","TOKEN_LIMIT":"4096"}}}"#
        let analyzed = try await service.analyzeMCPJSON(json)
        XCTAssertEqual(analyzed.fields.first(where: { $0.key == "CREDENTIAL" })?.classification, .literal)
        XCTAssertEqual(analyzed.fields.first(where: { $0.key == "TOKEN_LIMIT" })?.classification, .literal)
        let imported = try await service.importMCPJSON(json)
        let server = try XCTUnwrap(imported.servers.first)
        XCTAssertEqual(server.literalEnvironment?["CREDENTIAL"], "hidden-value")
        XCTAssertEqual(server.literalEnvironment?["TOKEN_LIMIT"], "4096")
    }
    func testProjectSelectsMCPServersBothDirectlyAndByTag() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let projectURL = root.appending(path: "project")
        try FileManager.default.createDirectory(at: projectURL, withIntermediateDirectories: true)
        let service = try SkillboxService(root: root.appending(path: "data"))
        let project = try await service.addProject(name: "mcp-tags", path: projectURL.path, tools: [.claude])
        let direct = MCPServer(name: "n8n", transport: .http, url: "https://example.test/mcp", tags: ["automation"])
        let tagged = MCPServer(name: "n8n-tailscale", transport: .http, url: "https://tailscale.example.test/mcp", tags: ["private"])
        try await service.saveMCPServer(direct); try await service.saveMCPServer(tagged)
        try await service.setMCPServers(projectID: project.id, serverIDs: [direct.id], tags: ["private"])
        let previews = try await service.previewMCP(projectID: project.id)
        let preview = try XCTUnwrap(previews.first)
        XCTAssertTrue(preview.content.contains("\"n8n\""))
        XCTAssertTrue(preview.content.contains("\"n8n-tailscale\""))
    }
    /// A library written before values moved into `mcp.json` still references them by account name
    /// in `mcp-secrets.json`. The editor rebuilds a server from exactly the fields it lists, so a
    /// reference it does not list is a value the next save deletes — silently, together with the
    /// header it authenticated. Listing them migrates the value instead, without changing a byte of
    /// what the project file ends up containing.
    func testLegacySecretReferenceIsShownAndMigratedInsteadOfBeingDropped() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let projectURL = root.appending(path: "project")
        try FileManager.default.createDirectory(at: projectURL, withIntermediateDirectories: true)
        let service = try SkillboxService(root: root.appending(path: "data"))
        try await service.store.replaceSecrets(["api:header:Authorization": "dummy-secret"])
        let server = MCPServer(name: "api", transport: .http, url: "https://example.test/mcp",
                               secretHeaders: ["Authorization": "api:header:Authorization"])
        try await service.saveMCPServer(server)
        let project = try await service.addProject(name: "web", path: projectURL.path, tools: [.claude])
        try await service.setMCPServers(projectID: project.id, serverIDs: [server.id], tags: [])
        let previewBefore = try await service.previewMCP(projectID: project.id)
        let before = try XCTUnwrap(previewBefore.first).content

        // The editor has to show the value, otherwise saving cannot preserve it.
        let fields = try await service.managedFields(serverID: server.id)
        XCTAssertEqual(fields.map(\.key), ["Authorization"])
        XCTAssertEqual(fields.first?.value, "Bearer dummy-secret")

        try await service.saveMCPServer(server, managedFields: fields)
        let servers = try await service.mcpConfiguration().servers
        let stored = try XCTUnwrap(servers.first)
        XCTAssertNil(stored.secretHeaders?["Authorization"], "referencja powinna zostać zmigrowana, nie zachowana")
        XCTAssertEqual(stored.literalHeaders?["Authorization"], "Bearer dummy-secret")

        // The whole point: the project file is byte-for-byte what it was before the migration.
        let previewAfter = try await service.previewMCP(projectID: project.id)
        let after = try XCTUnwrap(previewAfter.first).content
        XCTAssertEqual(after, before)
        XCTAssertTrue(after.contains("Bearer dummy-secret"), after)
    }
    func testExistingMCPFieldShowsRealSecretValueAndKeepsItWhenReclassified() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let service = try SkillboxService(root: root)
        let server = MCPServer(name: "api", transport: .http, url: "https://example.test/mcp", literalHeaders: ["Authorization": "initial"])
        try await service.saveMCPServer(server)
        var fields = try await service.managedFields(serverID: server.id)
        fields[0].value = "dummy-secret"
        try await service.saveMCPServer(server, managedFields: fields)
        // The editor shows the real value — nothing is masked in this local, single-user app.
        let managed = try await service.managedFields(serverID: server.id)
        var secretField = try XCTUnwrap(managed.first)
        XCTAssertEqual(secretField.value, "dummy-secret")
        // Saving again carries the same visible value forward. What decides where it lands is the
        // syntax alone: anything that is not `${VAR}` is stored as the value itself.
        secretField.classification = .literal
        try await service.saveMCPServer(server, managedFields: [secretField])
        let config = try await service.mcpConfiguration()
        XCTAssertEqual(config.servers.first?.literalHeaders?["Authorization"], "dummy-secret")
        XCTAssertNil(config.servers.first?.secretHeaders?["Authorization"])
    }
    func testMCPServerJSONExportIncludesSecretsPlainlyAndReclassifiesOnSave() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let service = try SkillboxService(root: root)
        let server = MCPServer(name: "api", transport: .stdio, command: "npx", arguments: ["-y", "pkg"], environment: ["TOKEN": "MY_TOKEN"], enabled: true, tags: ["seo"])
        try await service.saveMCPServer(server)
        var fields = try await service.managedFields(serverID: server.id)
        fields.append(MCPManagedField(location: .environment, key: "API_KEY", value: "sk-secret", classification: .literal))
        try await service.saveMCPServer(server, managedFields: fields)

        // The exported JSON shows every value as it really is, secrets included.
        let exported = try await service.exportMCPServerJSON(server.id)
        XCTAssertTrue(exported.contains("sk-secret"))
        XCTAssertTrue(exported.contains("API_KEY"))
        XCTAssertTrue(exported.contains("${MY_TOKEN}"))

        // Saving re-derives classification from scratch: API_KEY still looks like a secret, so it
        // stays local-only (now under its own name-based account) even though nothing masked it.
        let editedCommand = exported.replacingOccurrences(of: "\"npx\"", with: "\"npx2\"")
        let updated = try await service.updateMCPServerJSON(server.id, name: "api", json: editedCommand, enabled: true, tags: ["seo"])
        XCTAssertEqual(updated.command, "npx2")
        XCTAssertEqual(updated.literalEnvironment?["API_KEY"], "sk-secret")
        let managedAfterUpdate = try await service.managedFields(serverID: server.id)
        XCTAssertEqual(managedAfterUpdate.first { $0.key == "API_KEY" }?.value, "sk-secret")

        // Typing a value for a key that does not look like a secret keeps it a plain, backed-up value.
        let plain = #"{"command":"npx2","args":["-y","pkg"],"env":{"REGION":"eu-west-1"}}"#
        let final = try await service.updateMCPServerJSON(server.id, name: "api", json: plain, enabled: true, tags: ["seo"])
        XCTAssertEqual(final.literalEnvironment?["REGION"], "eu-west-1")
        XCTAssertNil(final.secretEnvironment)
    }
    func testReimportingServerReplacesItsLocalValues() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let service = try SkillboxService(root: root)
        let server = MCPServer(name: "api", transport: .http, url: "https://example.test/mcp")
        try await service.saveMCPServer(server)
        try await service.saveMCPServer(server, managedFields: [MCPManagedField(location: .header, key: "Authorization", value: "dummy-old", classification: .literal)])

        _ = try await service.importMCPJSON(#"{"api":{"type":"http","url":"https://example.test/mcp","headers":{"Authorization":"Bearer dummy-new"}}}"#)
        let updated = try await service.mcpConfiguration().servers.first
        XCTAssertEqual(updated?.literalHeaders?["Authorization"], "Bearer dummy-new")
    }
    func testCodexConflictIsDetectedForQuotedTableKey() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let projectURL = root.appending(path: "project")
        try FileManager.default.createDirectory(at: projectURL.appending(path: ".codex"), withIntermediateDirectories: true)
        try "[mcp_servers.\"api\"]\ncommand = \"ręcznie\"\n".write(to: projectURL.appending(path: ".codex/config.toml"), atomically: true, encoding: .utf8)
        let service = try SkillboxService(root: root.appending(path: "data"))
        let project = try await service.addProject(name: "app", path: projectURL.path, tools: [.codex])
        try await service.saveMCPServer(MCPServer(name: "api", transport: .stdio, command: "npx"))
        let servers = try await service.mcpConfiguration().servers.map(\.id)
        try await service.setMCPServers(projectID: project.id, serverIDs: servers, tags: [])
        await XCTAssertThrowsErrorAsync(try await service.previewMCP(projectID: project.id))
        XCTAssertTrue(try String(contentsOf: projectURL.appending(path: ".codex/config.toml"), encoding: .utf8).contains("ręcznie"))
    }
    func testCodexRendersDifferentlyNamedEnvironmentVariableWithSourceField() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let projectURL = root.appending(path: "project")
        try FileManager.default.createDirectory(at: projectURL, withIntermediateDirectories: true)
        let service = try SkillboxService(root: root.appending(path: "data"))
        try await service.setEnabledTools([.codex])
        let project = try await service.addProject(name: "app", path: projectURL.path, tools: [.codex])
        try await service.saveMCPServer(MCPServer(name: "api", transport: .stdio, command: "npx", environment: ["SERVER_TOKEN": "HOST_TOKEN", "SAME": "SAME"]))
        let servers = try await service.mcpConfiguration().servers.map(\.id)
        try await service.setMCPServers(projectID: project.id, serverIDs: servers, tags: [])
        let content = try await service.previewMCP(projectID: project.id).first { $0.tool == .codex }!.content
        XCTAssertTrue(content.contains(#"{ name = "SERVER_TOKEN", source = "HOST_TOKEN" }"#), content)
        XCTAssertTrue(content.contains(#""SAME""#), content)
    }
    func testSwitchingToJsoncStripsEntriesLeftBehindInOpencodeJson() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let projectURL = root.appending(path: "project")
        try FileManager.default.createDirectory(at: projectURL, withIntermediateDirectories: true)
        let service = try SkillboxService(root: root.appending(path: "data"))
        let project = try await service.addProject(name: "app", path: projectURL.path, tools: [.opencode])
        try await service.saveMCPServer(MCPServer(name: "api", transport: .http, url: "https://example.test/mcp"))
        let servers = try await service.mcpConfiguration().servers.map(\.id)
        try await service.setMCPServers(projectID: project.id, serverIDs: servers, tags: [])
        _ = try await service.syncMCP(projectID: project.id)
        XCTAssertTrue(try String(contentsOf: projectURL.appending(path: "opencode.json"), encoding: .utf8).contains("api"))

        try "{ \"mcp\": {} }".write(to: projectURL.appending(path: "opencode.jsonc"), atomically: true, encoding: .utf8)
        _ = try await service.syncMCP(projectID: project.id)
        XCTAssertTrue(try String(contentsOf: projectURL.appending(path: "opencode.jsonc"), encoding: .utf8).contains("api"))
        // The old file held nothing beyond the managed entry, so it disappears entirely instead
        // of lingering as an empty scaffold.
        XCTAssertFalse(FileManager.default.fileExists(atPath: projectURL.appending(path: "opencode.json").path), "opencode.json zawierał tylko wpisy Agentbox, więc znika w całości")
    }

    /// A server Vibe skips (SSE) never reaches `.vibe/config.toml`, so its literal header must not
    /// block a tracked `.vibe/config.toml` — only servers actually written to that file can leak.
    func testSkippedServerDoesNotBlockTrackedVibeConfig() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let project = root.appending(path: "project")
        try FileManager.default.createDirectory(at: project.appending(path: ".vibe"), withIntermediateDirectories: true)
        try "# vibe settings\n".write(to: project.appending(path: ".vibe/config.toml"), atomically: true, encoding: .utf8)
        _ = try ProcessRunner.run("/usr/bin/git", ["init"], cwd: project)
        _ = try ProcessRunner.run("/usr/bin/git", ["add", ".vibe/config.toml"], cwd: project)
        let sse = MCPServer(name: "stream", transport: .sse, url: "https://example.test/sse", literalHeaders: ["Authorization": "Bearer dummy-secret"])

        let vibe = try MCPRenderer.preview(tool: .vibe, project: project, servers: [sse])
        XCTAssertTrue(vibe.added.isEmpty)
        XCTAssertFalse(vibe.content.contains("dummy-secret"))
    }
}
