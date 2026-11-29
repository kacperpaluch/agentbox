import XCTest
@testable import SkillboxCore

final class GlobalSyncTests: AgentboxTestCase {
    func testGlobalSelectionIsPersistedAndSynchronizedIntoUserSkillDirectories() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let source = root.appending(path: "source/notes"); let home = root.appending(path: "home")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try "globalny".write(to: source.appending(path: "SKILL.md"), atomically: true, encoding: .utf8)
        let service = try SkillboxService(root: root.appending(path: "data"))
        try await service.setEnabledTools([.claude, .opencode])
        _ = try await service.addLocal(path: source.path)
        try await service.setSelection(AttachmentSelection(tools: [.claude, .opencode], skillIDs: ["notes"]), for: .global)

        let preview = try await service.previewGlobalSync(home: home)
        XCTAssertEqual(preview.map(\.added), [["notes"], ["notes"]])
        _ = try await service.syncGlobalSelection(home: home)
        XCTAssertEqual(try String(contentsOf: home.appending(path: ".claude/skills/notes/SKILL.md"), encoding: .utf8), "globalny")
        XCTAssertEqual(try String(contentsOf: home.appending(path: ".config/opencode/skills/notes/SKILL.md"), encoding: .utf8), "globalny")
        // Codex was never selected, so its directory must stay untouched.
        XCTAssertFalse(FileManager.default.fileExists(atPath: home.appending(path: ".codex/skills").path))

        let reloaded = try await service.selection(for: .global)
        XCTAssertEqual(reloaded.tools, [.claude, .opencode])
        XCTAssertEqual(reloaded.skillIDs, ["notes"])

        // Deselecting removes the managed copy again.
        try await service.setSelection(AttachmentSelection(), for: .global)
        _ = try await service.syncGlobalSelection(home: home)
        XCTAssertFalse(FileManager.default.fileExists(atPath: home.appending(path: ".claude/skills/notes").path))
    }

    /// A script edited straight in the library folder keeps `SKILL.md` and `updatedAt` as they
    /// were. The preview used to answer `~0` from the timestamp alone, on the Mac and in projects.
    func testScriptEditedInTheLibraryFolderIsReportedAsOutdated() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let source = root.appending(path: "source/notes"), home = root.appending(path: "home"), folder = root.appending(path: "app")
        for directory in [source.appending(path: "scripts"), home, folder] { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
        try "---\nname: notes\ndescription: Demo\n---\n".write(to: source.appending(path: "SKILL.md"), atomically: true, encoding: .utf8)
        try "print(1)\n".write(to: source.appending(path: "scripts/run.py"), atomically: true, encoding: .utf8)
        let service = try SkillboxService(root: root.appending(path: "data"))
        try await service.setEnabledTools([.claude])
        _ = try await service.addLocal(path: source.path)
        try await service.setSelection(AttachmentSelection(tools: [.claude], skillIDs: ["notes"]), for: .global)
        let project = try await service.addProject(Project(name: "app", path: folder.path), selection: AttachmentSelection(tools: [.claude], skillIDs: ["notes"]))
        _ = try await service.syncGlobalSelection(home: home)
        _ = try await service.syncProjectTransaction(projectID: project.id)

        try "print(2)\n".write(to: root.appending(path: "data/skills/notes/scripts/run.py"), atomically: true, encoding: .utf8)
        let global = try await service.previewGlobalSync(home: home), local = try await service.previewProjectSync(projectID: project.id)
        XCTAssertEqual(global.map(\.updated), [["notes"]])
        XCTAssertEqual(local.skills.map(\.updated), [["notes"]])
        guard case .pending(_, 1, _) = try await service.projectStatuses().first?.state else { return XCTFail("oczekiwano ~1 w statusie projektu") }

        _ = try await service.syncGlobalSelection(home: home)
        _ = try await service.syncProjectTransaction(projectID: project.id)
        for copy in [home.appending(path: ".claude/skills/notes/scripts/run.py"), folder.appending(path: ".claude/skills/notes/scripts/run.py")] {
            XCTAssertEqual(try String(contentsOf: copy, encoding: .utf8), "print(2)\n")
        }
        let globalAfter = try await service.previewGlobalSync(home: home), localAfter = try await service.previewProjectSync(projectID: project.id)
        XCTAssertEqual(globalAfter.map(\.updated), [[]])
        XCTAssertEqual(localAfter.skills.map(\.updated), [[]])
    }

    /// A copy edited in `~/.claude/skills` is reported like a project's, and adopting it puts the
    /// edit into the library instead of letting the next sync overwrite it.
    func testCopyEditedInTheUserDirectoryIsReportedAndAdopted() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let source = root.appending(path: "source/notes"), home = root.appending(path: "home")
        for directory in [source, home] { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
        try "---\nname: notes\ndescription: Demo\n---\nwersja 1\n".write(to: source.appending(path: "SKILL.md"), atomically: true, encoding: .utf8)
        let service = try SkillboxService(root: root.appending(path: "data"))
        try await service.setEnabledTools([.claude])
        _ = try await service.addLocal(path: source.path)
        try await service.setSelection(AttachmentSelection(tools: [.claude], skillIDs: ["notes"]), for: .global)
        _ = try await service.syncGlobalSelection(home: home)
        let none = try await service.driftedGlobalSkills(home: home)
        XCTAssertTrue(none.isEmpty)

        let copy = home.appending(path: ".claude/skills/notes/SKILL.md")
        try "---\nname: notes\ndescription: Demo\n---\npoprawka na Macu\n".write(to: copy, atomically: true, encoding: .utf8)
        let drifted = try await service.driftedGlobalSkills(home: home)
        XCTAssertEqual(drifted.map(\.skillID), ["notes"])
        XCTAssertNil(drifted.first?.projectID)
        XCTAssertEqual(drifted.first?.tool, .claude)

        _ = try await service.adoptSkillChanges(drifted)
        let library = try await service.skillMarkdown(skillID: "notes")
        XCTAssertTrue(library.contains("poprawka na Macu"))
        let after = try await service.previewGlobalSync(home: home)
        XCTAssertEqual(after.map(\.updated), [[]], "kopia, z której przejęto zmianę, jest już aktualna")
        let remaining = try await service.driftedGlobalSkills(home: home)
        XCTAssertTrue(remaining.isEmpty)
    }

    /// Synchronizing a Mac whose copies already match rewrites nothing; a library change still lands.
    func testUnchangedClientIsNotRewritten() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let source = root.appending(path: "source/notes"), home = root.appending(path: "home")
        for directory in [source, home] { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
        try "---\nname: notes\ndescription: Demo\n---\n".write(to: source.appending(path: "SKILL.md"), atomically: true, encoding: .utf8)
        let service = try SkillboxService(root: root.appending(path: "data"))
        try await service.setEnabledTools([.claude])
        _ = try await service.addLocal(path: source.path)
        try await service.setSelection(AttachmentSelection(tools: [.claude], skillIDs: ["notes"]), for: .global)
        _ = try await service.syncGlobalSelection(home: home)

        let copy = home.appending(path: ".claude/skills/notes/SKILL.md")
        let past = Date(timeIntervalSince1970: 1_000_000)
        try FileManager.default.setAttributes([.modificationDate: past], ofItemAtPath: copy.path)
        _ = try await service.syncGlobalSelection(home: home)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: copy.path)[.modificationDate] as? Date, past)

        try "---\nname: notes\ndescription: Demo\n---\nnowe\n".write(to: root.appending(path: "data/skills/notes/SKILL.md"), atomically: true, encoding: .utf8)
        _ = try await service.syncGlobalSelection(home: home)
        XCTAssertTrue(try String(contentsOf: copy, encoding: .utf8).contains("nowe"))
    }

    /// The second client fails; the first one, already written, must come back as it was.
    func testFailingClientRollsBackTheClientsAlreadyWritten() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let home = root.appending(path: "home")
        let service = try SkillboxService(root: root.appending(path: "data"))
        try await service.setEnabledTools([.claude, .opencode])
        for id in ["old", "new"] {
            let source = root.appending(path: "source/\(id)")
            try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
            try id.write(to: source.appending(path: "SKILL.md"), atomically: true, encoding: .utf8)
            _ = try await service.addLocal(path: source.path)
        }
        try await service.setSelection(AttachmentSelection(tools: [.claude, .opencode], skillIDs: ["old"]), for: .global)
        _ = try await service.syncGlobalSelection(home: home)
        let claude = home.appending(path: ".claude/skills")
        let before = try SkillTree.read(claude)

        try await service.setSelection(AttachmentSelection(tools: [.claude, .opencode], skillIDs: ["new"]), for: .global)
        defer { SkillboxService.injectedFailure = nil }
        SkillboxService.injectedFailure = { if $0 == "global:opencode" { throw SkillboxError.commandFailed("wymuszony błąd") } }
        await XCTAssertThrowsErrorAsync(try await service.syncGlobalSelection(home: home))
        XCTAssertEqual(try SkillTree.read(claude), before, "Claude wraca do stanu sprzed synchronizacji")
    }

    // MARK: Global document

    private func docLibrary() throws -> (SkillboxService, home: URL, root: URL) {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let home = root.appending(path: "home")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        return (try SkillboxService(root: root.appending(path: "data")), home, root)
    }

    private func text(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }

    /// Every ticked client gets the full text in its own user-level file — Claude Code in
    /// `CLAUDE.md`, the others in `AGENTS.md` — and loses it again when the document is unpicked.
    func testGlobalDocumentReachesEveryTickedClientAndLeavesWithIt() async throws {
        let (service, home, _) = try docLibrary()
        try await service.setEnabledTools([.claude, .codex, .vibe])
        let fm = FileManager.default
        try await service.createDoc(id: "zasady", content: "Odpowiadaj po polsku.")
        // An empty placeholder holds nothing to lose, so it is taken over instead of blocking.
        try fm.createDirectory(at: home.appending(path: ".codex"), withIntermediateDirectories: true)
        try "".write(to: Tool.codex.globalDocURL(home: home), atomically: true, encoding: .utf8)
        try await service.setSelection(AttachmentSelection(tools: [.claude, .codex, .vibe], docIDs: ["zasady"]), for: .global)

        let preview = try await service.previewGlobalDocs(home: home)
        XCTAssertEqual(preview.map(\.tool), [.claude, .codex, .vibe])
        XCTAssertTrue(preview.allSatisfy { $0.changed && $0.added == ["zasady"] })
        _ = try await service.syncGlobalSelection(home: home)
        for tool in [Tool.claude, .codex, .vibe] {
            XCTAssertEqual(try text(tool.globalDocURL(home: home)), "Odpowiadaj po polsku.\n", "\(tool)")
        }
        XCTAssertEqual(Tool.claude.globalDocURL(home: home).lastPathComponent, "CLAUDE.md")
        XCTAssertFalse(fm.fileExists(atPath: Tool.opencode.globalDocURL(home: home).path), "OpenCode nie był zaznaczony")
        let settled = try await service.previewGlobalDocs(home: home)
        XCTAssertFalse(settled.contains(where: \.changed))

        try await service.saveDocContent(docID: "zasady", name: "", content: "Odpowiadaj krótko.")
        let edited = try await service.previewGlobalDocs(home: home)
        XCTAssertTrue(edited.allSatisfy(\.updated), "\(edited)")
        _ = try await service.syncGlobalSelection(home: home)
        XCTAssertEqual(try text(Tool.vibe.globalDocURL(home: home)), "Odpowiadaj krótko.\n")

        try await service.setSelection(AttachmentSelection(tools: [.claude, .codex, .vibe]), for: .global)
        let unpicked = try await service.previewGlobalDocs(home: home)
        XCTAssertTrue(unpicked.allSatisfy { $0.removed == ["zasady"] })
        _ = try await service.syncGlobalSelection(home: home)
        for tool in [Tool.claude, .codex, .vibe] {
            let file = tool.globalDocURL(home: home)
            XCTAssertFalse(fm.fileExists(atPath: file.path), "\(tool)")
            XCTAssertFalse(fm.fileExists(atPath: file.deletingLastPathComponent().appending(path: ".skillbox").path), "\(tool): manifest znika razem z plikiem")
        }
        let gone = try await service.previewGlobalDocs(home: home)
        XCTAssertTrue(gone.isEmpty, "bez dokumentu i bez śladów nic nie jest czytane")
    }

    /// Removing the document takes back the file Agentbox wrote for every enabled client.
    func testRemovingTheDocumentTakesItFromEveryClient() async throws {
        let (service, home, _) = try docLibrary()
        try await service.setEnabledTools([.claude, .opencode])
        try await service.createDoc(id: "zasady", content: "tekst")
        try await service.setSelection(AttachmentSelection(tools: [.claude, .opencode], docIDs: ["zasady"]), for: .global)
        _ = try await service.syncGlobalSelection(home: home)
        try await service.setSelection(AttachmentSelection(docIDs: []), for: .global)

        let preview = try await service.previewGlobalDocs(home: home)
        XCTAssertEqual(preview.first { $0.tool == .opencode }?.removed, ["zasady"])
        _ = try await service.syncGlobalSelection(home: home)
        XCTAssertFalse(FileManager.default.fileExists(atPath: Tool.opencode.globalDocURL(home: home).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: Tool.claude.globalDocURL(home: home).path))
    }

    /// A `CLAUDE.md` the user wrote is not Agentbox's to replace, and the conflict is found before
    /// anything is written — the skills of the same run stay out too.
    func testOwnGlobalInstructionsStopTheWholeRun() async throws {
        let (service, home, root) = try docLibrary()
        try await service.setEnabledTools([.claude])
        let source = root.appending(path: "source/notes")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try "skill".write(to: source.appending(path: "SKILL.md"), atomically: true, encoding: .utf8)
        _ = try await service.addLocal(path: source.path)
        try await service.createDoc(id: "zasady", content: "tekst")
        let own = Tool.claude.globalDocURL(home: home)
        try FileManager.default.createDirectory(at: own.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "moje własne".write(to: own, atomically: true, encoding: .utf8)
        try await service.setSelection(AttachmentSelection(tools: [.claude], skillIDs: ["notes"], docIDs: ["zasady"]), for: .global)

        await XCTAssertThrowsErrorAsync(try await service.syncGlobalSelection(home: home))
        XCTAssertEqual(try text(own), "moje własne")
        XCTAssertFalse(FileManager.default.fileExists(atPath: home.appending(path: ".claude/skills/notes").path))
    }

    /// The last document write fails: skills and the documents written before it come back.
    func testFailingDocumentRollsBackSkillsAndEarlierDocuments() async throws {
        let (service, home, root) = try docLibrary()
        try await service.setEnabledTools([.claude, .vibe])
        let source = root.appending(path: "source/notes")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try "skill".write(to: source.appending(path: "SKILL.md"), atomically: true, encoding: .utf8)
        _ = try await service.addLocal(path: source.path)
        try await service.createDoc(id: "stary", content: "stary")
        try await service.createDoc(id: "nowy", content: "nowy")
        try await service.setSelection(AttachmentSelection(tools: [.claude, .vibe], docIDs: ["stary"]), for: .global)
        _ = try await service.syncGlobalSelection(home: home)

        try await service.setSelection(AttachmentSelection(tools: [.claude, .vibe], skillIDs: ["notes"], docIDs: ["nowy"]), for: .global)
        defer { SkillboxService.injectedFailure = nil }
        SkillboxService.injectedFailure = { if $0 == "global-doc:vibe" { throw SkillboxError.commandFailed("wymuszony błąd") } }
        await XCTAssertThrowsErrorAsync(try await service.syncGlobalSelection(home: home))
        SkillboxService.injectedFailure = nil

        XCTAssertEqual(try text(Tool.claude.globalDocURL(home: home)), "stary\n")
        XCTAssertFalse(FileManager.default.fileExists(atPath: home.appending(path: ".claude/skills/notes").path))
        let again = try await service.previewGlobalDocs(home: home)
        XCTAssertTrue(again.allSatisfy { $0.added == ["nowy"] && $0.removed == ["stary"] }, "manifesty też wróciły: \(again)")
    }

    /// Two documents assigned to the Mac is a conflict, as it is in a project.
    func testTwoDocumentsAssignedToTheMacIsAConflict() async throws {
        let (service, home, _) = try docLibrary()
        try await service.setEnabledTools([.claude])
        try await service.createDoc(id: "a", content: "a")
        try await service.createDoc(id: "b", content: "b")
        try await service.setSelection(AttachmentSelection(tools: [.claude], docIDs: ["a", "b"]), for: .global)
        await XCTAssertThrowsErrorAsync(try await service.previewGlobalDocs(home: home))
        XCTAssertFalse(FileManager.default.fileExists(atPath: Tool.claude.globalDocURL(home: home).path))
    }
}
