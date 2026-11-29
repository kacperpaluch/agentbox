import XCTest
@testable import SkillboxCore

/// `AttachmentSelection` is a façade over three storage shapes that predate it — skills inline on
/// `Project`/`ProjectRoot`, servers and docs in side maps, the global choice as loose fields on
/// `LocalConfiguration`. These tests pin the property that makes it safe to build on: reading a
/// place and writing the result straight back changes nothing, for every kind of place.
final class AttachmentSelectionTests: AgentboxTestCase {
    /// Builds a library with one skill, one server, one document and one standalone project.
    private func makeService() async throws -> (SkillboxService, URL, Project, MCPServer) {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let source = root.appending(path: "source/demo")
        let projectURL = root.appending(path: "app")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: projectURL, withIntermediateDirectories: true)
        try "---\nname: demo\ndescription: Demo\n---\n".write(to: source.appending(path: "SKILL.md"), atomically: true, encoding: .utf8)

        let service = try SkillboxService(root: root.appending(path: "data"))
        _ = try await service.addLocal(path: source.path)
        try await service.setTags(skillID: "demo", tags: ["web"])
        try await service.saveMCPServer(MCPServer(name: "probe", transport: .stdio, command: "echo", tags: ["web"]))
        let server = try await service.mcpConfiguration().servers.first { $0.name == "probe" }!
        _ = try await service.createDoc(id: "zasady", name: "Zasady", tags: ["web"], content: "# Zasady\n")

        let project = try await service.addProject(
            Project(name: "app", path: projectURL.path, tools: [.claude], skillIDs: ["demo"]),
            serverIDs: [server.id], serverTags: [], docIDs: ["zasady"], docTags: []
        )
        return (service, root, project, server)
    }

    func testSelectionRoundTripsForAStandaloneProject() async throws {
        let (service, _, project, server) = try await makeService()

        let before = try await service.selection(for: .project(project.id))
        XCTAssertEqual(before.tools, Tool.allCases)
        XCTAssertEqual(before.skillIDs, ["demo"])
        XCTAssertEqual(before.serverIDs, [server.id])
        XCTAssertEqual(before.docIDs, ["zasady"])

        try await service.setSelection(before, for: .project(project.id))
        let after = try await service.selection(for: .project(project.id))
        XCTAssertEqual(before, after)
    }

    func testSelectionRoundTripsForAParentFolderAndIsCopiedToEveryProject() async throws {
        let (service, root, _, server) = try await makeService()
        let workspace = root.appending(path: "workspace")
        for name in ["alpha", "beta"] {
            try FileManager.default.createDirectory(at: workspace.appending(path: name), withIntermediateDirectories: true)
        }
        _ = try await service.addProjectRoot(
            ProjectRoot(name: "workspace", path: workspace.path, tools: [.claude, .codex], skillIDs: ["demo"]),
            folders: [workspace.appending(path: "alpha").path, workspace.appending(path: "beta").path],
            serverIDs: [server.id], serverTags: [], docIDs: ["zasady"], docTags: []
        )

        // The folder is a group only: it has no record of its own.
        let folder = try await service.projectRoots().first { $0.name == "workspace" }!
        let storedInConfig = try await service.allSelections()
        XCTAssertNil(storedInConfig[folder.id.uuidString], "folder nie jest już miejscem z wyborem")

        // Every project got the same copy, and reads it back unchanged.
        for name in ["alpha", "beta"] {
            let project = try await service.listProjects().first { $0.name == name }!
            let before = try await service.selection(for: .project(project.id))
            XCTAssertEqual(Set(before.tools), Set(Tool.allCases))
            XCTAssertEqual(before.serverIDs, [server.id])
            XCTAssertEqual(before.docIDs, ["zasady"])
            try await service.setSelection(before, for: .project(project.id))
            let after = try await service.selection(for: .project(project.id))
            XCTAssertEqual(before, after)
        }
    }

    func testBulkEditWritesTheSameChoiceToEverySelectedProject() async throws {
        let (service, root, first, server) = try await makeService()
        let secondURL = root.appending(path: "second")
        try FileManager.default.createDirectory(at: secondURL, withIntermediateDirectories: true)
        let second = try await service.addProject(name: "second", path: secondURL.path, tools: [.codex])

        let choice = AttachmentSelection(tools: [.claude, .codex], skillIDs: ["demo"], serverIDs: [server.id], docIDs: ["zasady"])
        try await service.setSelection(choice, forProjects: [first.id, second.id], manageGitignore: true)

        for id in [first.id, second.id] {
            let stored = try await service.selection(for: .project(id))
            XCTAssertEqual(Set(stored.tools), Set(Tool.allCases))
            XCTAssertEqual(stored.skillIDs, ["demo"])
            XCTAssertEqual(stored.serverIDs, [server.id])
        }
        let stored = try await service.storedProjects()
        XCTAssertTrue(stored.allSatisfy { $0.manageGitignore == true })
    }

    func testSelectionRoundTripsForTheGlobalTarget() async throws {
        let (service, _, _, _) = try await makeService()

        try await service.setSelection(
            AttachmentSelection(tools: [.claude, .opencode], skillIDs: ["demo"], skillTags: ["Wszedzie"]),
            for: .global
        )
        let stored = try await service.selection(for: .global)
        XCTAssertEqual(Set(stored.tools), Set(Tool.allCases))
        XCTAssertEqual(stored.skillIDs, ["demo"])
        XCTAssertEqual(stored.skillTags, [], "tag nie jest już częścią wyboru")

        try await service.setSelection(stored, for: .global)
        let reread = try await service.selection(for: .global)
        XCTAssertEqual(stored, reread)
    }

    /// A tag is not stored in a selection: it neither pulls a skill in later nor leaves a second
    /// source of truth behind.
    func testGlobalTargetDropsTagFieldsOnSave() async throws {
        let (service, _, _, _) = try await makeService()
        try await service.setSelection(
            AttachmentSelection(tools: [.claude], skillIDs: ["demo"], skillTags: ["web"]),
            for: .global
        )
        let stored = try await service.selection(for: .global)
        XCTAssertEqual(stored.skillIDs, ["demo"])
        XCTAssertEqual(stored.skillTags, [])
    }

    /// The façade must not become a second, disagreeing way to write the same thing: what it stores
    /// has to be exactly what the per-type methods behind it store.
    func testFacadeWritesTheSameRecordsAsThePerTypeMethods() async throws {
        let (service, _, project, server) = try await makeService()

        try await service.setSelection(
            AttachmentSelection(tools: [.claude, .codex], skillIDs: ["demo"], serverIDs: [server.id], docIDs: ["zasady"]),
            for: .project(project.id)
        )

        let stored = try await service.storedProjects().first { $0.id == project.id }!
        XCTAssertEqual(Set(stored.tools), Set(Tool.allCases))
        XCTAssertEqual(stored.skillIDs, ["demo"])
        let record = try await service.storedSelection(id: project.id)
        XCTAssertEqual(record.serverIDs, [server.id])
        XCTAssertEqual(record.docIDs, ["zasady"])
    }

    /// Legacy tag fields are cleared on save; the ids named directly are exactly what stays.
    func testFacadeClearsLegacyTagFieldsOnSave() async throws {
        let (service, _, project, server) = try await makeService()

        try await service.setSelection(
            AttachmentSelection(
                tools: [.claude],
                skillIDs: ["demo"], skillTags: ["web"],
                serverIDs: [server.id], serverTags: ["web"],
                docIDs: ["zasady"], docTags: ["web"]
            ),
            for: .project(project.id)
        )

        let stored = try await service.selection(for: .project(project.id))
        XCTAssertEqual(stored.skillIDs, ["demo"])
        XCTAssertEqual(stored.serverIDs, [server.id])
        XCTAssertEqual(stored.docIDs, ["zasady"])
        XCTAssertEqual(stored.skillTags, [])
        XCTAssertEqual(stored.serverTags, [])
        XCTAssertEqual(stored.docTags, [])
    }
}
