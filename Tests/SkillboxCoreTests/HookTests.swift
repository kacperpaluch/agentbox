import XCTest
@testable import SkillboxCore

final class HookTests: AgentboxTestCase {
    private func library() throws -> (SkillboxService, URL) {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return (try SkillboxService(root: root.appending(path: "data")), root)
    }

    private func project(_ name: String, in root: URL, service: SkillboxService) async throws -> (Project, URL) {
        let folder = root.appending(path: name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return (try await service.addProject(name: name, path: folder.path), folder)
    }

    private func json(_ url: URL) throws -> [String: Any] {
        try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }

    private func groups(_ url: URL, _ event: String) throws -> [[String: Any]] {
        ((try json(url)["hooks"] as? [String: Any])?[event] as? [[String: Any]]) ?? []
    }

    private let format = HookDefinition(name: "fmt", event: "PostToolUse", matcher: "Edit|Write", command: "swift-format -i .", timeout: 30)

    func testProjectHooksSitBesideTheUsersSettingsAndLeaveWithoutThem() async throws {
        let (service, root) = try library()
        let (project, folder) = try await project("app", in: root, service: service)
        let settings = folder.appending(path: ".claude/settings.local.json"), codex = folder.appending(path: ".codex/hooks.json")
        try FileManager.default.createDirectory(at: settings.deletingLastPathComponent(), withIntermediateDirectories: true)
        let own = #"{"permissions":{"allow":["Bash(ls)"]},"hooks":{"Stop":[{"hooks":[{"type":"command","command":"say done"}]}]}}"#
        try own.write(to: settings, atomically: true, encoding: .utf8)
        let hook = try await service.saveHook(format)
        try await service.assign(.hook(hook.id), adding: [.project(project.id)], removing: [])

        let preview = try await service.previewProjectSync(projectID: project.id)
        XCTAssertEqual(Set(preview.hooks.map(\.tool)), [.claude, .codex])
        XCTAssertEqual(preview.hooks.flatMap(\.added), ["fmt", "fmt"])
        try await service.syncProjectTransaction(projectID: project.id)

        let claude = try json(settings)
        XCTAssertEqual((claude["permissions"] as? [String: Any])?["allow"] as? [String], ["Bash(ls)"], "cudze ustawienia zostają")
        XCTAssertEqual(try groups(settings, "Stop").count, 1, "własny hook użytkownika zostaje")
        let written = try XCTUnwrap(try groups(settings, "PostToolUse").first)
        XCTAssertEqual(written["matcher"] as? String, "Edit|Write")
        XCTAssertEqual((written["hooks"] as? [[String: Any]])?.first?["timeout"] as? Int, 30)
        XCTAssertEqual(try groups(codex, "PostToolUse").count, 1)
        let statuses = try await service.projectStatuses()
        XCTAssertEqual(statuses.first?.state, .synced, "drugi raz nie ma nic do zapisania")

        var corrected = hook; corrected.command = "swiftformat ."
        try await service.saveHook(corrected)
        let update = try await service.previewProjectSync(projectID: project.id)
        XCTAssertEqual(update.hooks.flatMap(\.updated), ["fmt", "fmt"])
        try await service.syncProjectTransaction(projectID: project.id)
        XCTAssertEqual(try groups(settings, "PostToolUse").count, 1, "poprawka zastępuje grupę w miejscu, nie dopisuje drugiej")
        XCTAssertEqual(Self.commands(try groups(settings, "PostToolUse")), ["swiftformat ."])

        try await service.assign(.hook(hook.id), adding: [], removing: [.project(project.id)])
        try await service.syncProjectTransaction(projectID: project.id)
        XCTAssertNil((try json(settings)["hooks"] as? [String: Any])?["PostToolUse"])
        XCTAssertEqual(try groups(settings, "Stop").count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: codex.path), "plik z samymi hookami Agentboxa znika")
        XCTAssertFalse(FileManager.default.fileExists(atPath: HookRenderer.projectManifest(folder).path))
    }

    func testHookEditedInTheProjectStopsTheSyncUntilOverwritten() async throws {
        let (service, root) = try library()
        let (project, folder) = try await project("app", in: root, service: service)
        let hook = try await service.saveHook(HookDefinition(name: "fmt", event: "PostToolUse", command: "swift-format -i .", tools: [.claude]))
        try await service.assign(.hook(hook.id), adding: [.project(project.id)], removing: [])
        try await service.syncProjectTransaction(projectID: project.id)
        let settings = folder.appending(path: ".claude/settings.local.json")
        var text = try String(contentsOf: settings, encoding: .utf8)
        text = text.replacingOccurrences(of: "\"type\" : \"command\"", with: "\"type\" : \"command\", \"timeout\" : 5")
        try text.write(to: settings, atomically: true, encoding: .utf8)

        let preview = try await service.previewProjectSync(projectID: project.id)
        XCTAssertEqual(preview.edits, ["hook fmt (.claude/settings.local.json)"])
        await XCTAssertThrowsErrorAsync(try await service.syncProjectTransaction(projectID: project.id))
        XCTAssertEqual(try String(contentsOf: settings, encoding: .utf8), text, "zablokowana synchronizacja niczego nie zapisuje")
        try await service.syncProjectTransaction(projectID: project.id, overwritingEdits: true)
        let groups = try groups(settings, "PostToolUse")
        XCTAssertEqual(groups.count, 1)
        XCTAssertNil((groups.first?["hooks"] as? [[String: Any]])?.first?["timeout"])
    }

    func testAHandWrittenCopyIsTakenOverAndADamagedFileIsLeftAlone() async throws {
        let (service, root) = try library()
        let (project, folder) = try await project("app", in: root, service: service)
        let hook = try await service.saveHook(HookDefinition(name: "stop", event: "Stop", command: "say done", tools: [.codex]))
        try await service.assign(.hook(hook.id), adding: [.project(project.id)], removing: [])
        let codex = folder.appending(path: ".codex/hooks.json")
        try FileManager.default.createDirectory(at: codex.deletingLastPathComponent(), withIntermediateDirectories: true)
        try #"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"say done"}]}]}}"#.write(to: codex, atomically: true, encoding: .utf8)
        try await service.syncProjectTransaction(projectID: project.id)
        XCTAssertEqual(try groups(codex, "Stop").count, 1, "identyczna grupa nie jest dopisywana drugi raz")
        XCTAssertNotNil(try HookRenderer.manifest(HookRenderer.projectManifest(folder))["codex"]?["stop"])

        try "{ nie json".write(to: codex, atomically: true, encoding: .utf8)
        await XCTAssertThrowsErrorAsync(try await service.syncProjectTransaction(projectID: project.id, overwritingEdits: true))
        XCTAssertEqual(try String(contentsOf: codex, encoding: .utf8), "{ nie json")
    }

    func testTheLibraryRefusesHooksAClientCannotRun() async throws {
        let (service, _) = try library()
        await XCTAssertThrowsErrorAsync(try await service.saveHook(HookDefinition(name: "n", event: "Notification", command: "say hi")))
        await XCTAssertThrowsErrorAsync(try await service.saveHook(HookDefinition(name: "n", event: "Stopp", command: "say hi", tools: [.claude])))
        await XCTAssertThrowsErrorAsync(try await service.saveHook(HookDefinition(name: "z spacją", event: "Stop", command: "say hi")))
        await XCTAssertThrowsErrorAsync(try await service.saveHook(HookDefinition(name: "n", event: "Stop", command: "say hi", tools: [.opencode])))
        await XCTAssertThrowsErrorAsync(try await service.saveHook(HookDefinition(name: "n", event: "Stop", command: "  ")))
        let saved = try await service.saveHook(HookDefinition(name: "n", event: "Notification", command: "say hi", tools: [.claude, .claude]))
        XCTAssertEqual(saved.tools, [.claude])
        await XCTAssertThrowsErrorAsync(try await service.saveHook(HookDefinition(name: "N", event: "Stop", command: "say hi")))
    }

    func testThisMacGetsHooksInTheUserFilesAndAFailureUndoesEverything() async throws {
        let (service, root) = try library()
        let home = root.appending(path: "home")
        let settings = home.appending(path: ".claude/settings.json"), codex = home.appending(path: ".codex/hooks.json")
        try FileManager.default.createDirectory(at: settings.deletingLastPathComponent(), withIntermediateDirectories: true)
        let own = #"{"model":"opus"}"#
        try own.write(to: settings, atomically: true, encoding: .utf8)
        let hook = try await service.saveHook(HookDefinition(name: "done", event: "Stop", command: "say done"))
        try await service.assign(.hook(hook.id), adding: [.global], removing: [])

        SkillboxService.injectedFailure = { if $0 == "hooks:codex" { throw SkillboxError.commandFailed("wymuszony błąd") } }
        await XCTAssertThrowsErrorAsync(try await service.syncGlobalSelection(home: home))
        SkillboxService.injectedFailure = nil
        XCTAssertEqual(try String(contentsOf: settings, encoding: .utf8), own, "nieudany zapis Codex cofa też plik Claude")
        XCTAssertFalse(FileManager.default.fileExists(atPath: codex.path))

        try await service.syncGlobalSelection(home: home)
        XCTAssertEqual(try json(settings)["model"] as? String, "opus")
        XCTAssertEqual(Self.commands(try groups(settings, "Stop")), ["say done"])
        XCTAssertEqual(Self.commands(try groups(codex, "Stop")), ["say done"])
        let again = try await service.previewGlobalHooks(home: home)
        XCTAssertFalse(again.contains(where: \.changed))
        let history = try await service.mcpBackups()
        XCTAssertTrue(history.contains { $0.file == settings.standardizedFileURL.path }, "poprzednia wersja settings.json trafia do kopii")

        try await service.deleteHooks(ids: [hook.id])
        let selection = try await service.selection(for: .global)
        XCTAssertEqual(selection.hookIDs, [])
        try await service.syncGlobalSelection(home: home)
        XCTAssertEqual(try json(settings).keys.sorted(), ["model"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: codex.path))
    }

    func testUnsyncTakesTheHooksAway() async throws {
        let (service, root) = try library()
        let (project, folder) = try await project("app", in: root, service: service)
        let hook = try await service.saveHook(HookDefinition(name: "done", event: "Stop", command: "say done"))
        try await service.assign(.hook(hook.id), adding: [.project(project.id)], removing: [])
        try await service.syncProjectTransaction(projectID: project.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appending(path: ".claude/settings.local.json").path))
        let removed = try await service.unsyncProject(id: project.id)
        XCTAssertTrue(removed.contains("settings.local.json: hook done"))
        for path in [".claude/settings.local.json", ".codex/hooks.json", ".skillbox"] {
            XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appending(path: path).path), path)
        }
    }

    func testHooksFromTheTerminal() async throws {
        let (service, root) = try library()
        let (_, folder) = try await project("app", in: root, service: service)
        let home = root.appending(path: "home")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        func run(_ args: [String]) async throws -> [String] { try await AgentboxCommand.run(args, service: service, home: home, environment: [:]) }
        _ = try await run(["hook", "add", "fmt", "--event", "PostToolUse", "--matcher", "Edit", "--command", "swift-format -i .", "--timeout", "30", "--tools", "claude"])
        _ = try await run(["hook", "set", "fmt", "--matcher", "", "--timeout", ""])
        var hooks = try await service.libraryHooks()
        var hook = try XCTUnwrap(hooks.first)
        XCTAssertEqual(hook.matcher, ""); XCTAssertNil(hook.timeout); XCTAssertEqual(hook.tools, [.claude])
        await XCTAssertThrowsErrorAsync(try await run(["hook", "add", "x", "--event", "Notification", "--command", "say", "--tools", "codex"]))
        _ = try await run(["project", "set", "app", "--add-hooks", "fmt"])
        let listed = try await run(["hook", "list"])
        XCTAssertTrue(listed.first?.hasSuffix("1 projekt") == true, listed.joined(separator: "\n"))
        let synced = try await run(["sync", "project", "app"])
        XCTAssertTrue(synced.contains { $0.contains("claude hooki: +1") }, synced.joined(separator: "\n"))
        XCTAssertEqual(Self.commands(try groups(folder.appending(path: ".claude/settings.local.json"), "PostToolUse")), ["swift-format -i ."])
        _ = try await run(["assign", "hook", "fmt", "--global", "on"])
        let dry = try await run(["sync", "global", "--dry-run"])
        XCTAssertTrue(dry.contains { $0.hasPrefix("claude hooki: +1") }, dry.joined(separator: "\n"))
        let events = try await run(["hook", "events"])
        XCTAssertTrue(events.contains("Notification\tclaude"))
        _ = try await run(["sync", "global", "--hooks", "", "--dry-run"])
        hooks = try await service.libraryHooks()
        hook = try XCTUnwrap(hooks.first)
        let usage = try await service.usage(ofHook: hook.id)
        XCTAssertEqual(usage, UsageReport(projects: ["app"], global: true), "--dry-run nie zapisuje wyboru")
        _ = try await run(["hook", "remove", "fmt"])
        let left = try await service.libraryHooks()
        XCTAssertTrue(left.isEmpty)
    }

    private static func commands(_ groups: [[String: Any]]) -> [String] { groups.flatMap { HookRenderer.commands(in: $0) } }

    /// The program a hook starts, read the way the shell would for the cases that matter: a
    /// leading variable assignment, `~`, a project-relative path, and the forms only a shell knows.
    func testHookProgramIsReadFromTheCommand() {
        XCTAssertEqual(SkillboxService.hookProgram("swift-format -i .", home: "/h"), "swift-format")
        XCTAssertEqual(SkillboxService.hookProgram("LANG=C jq '.x'", home: "/h"), "jq")
        XCTAssertEqual(SkillboxService.hookProgram("~/bin/lint.sh --fix", home: "/h"), "/h/bin/lint.sh")
        XCTAssertEqual(SkillboxService.hookProgram("\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/a.sh", home: "/h"), "$CLAUDE_PROJECT_DIR/.claude/hooks/a.sh")
        XCTAssertEqual(SkillboxService.hookProgram("${CLAUDE_PROJECT_DIR}/.claude/hooks/a.sh", home: "/h"), "$CLAUDE_PROJECT_DIR/.claude/hooks/a.sh")
        XCTAssertNil(SkillboxService.hookProgram("echo gotowe", home: "/h"))
        XCTAssertNil(SkillboxService.hookProgram("$EDITOR plik", home: "/h"))
        XCTAssertNil(SkillboxService.hookProgram("   ", home: "/h"))
    }

    /// The check finds the program on PATH, at an absolute path and in each project that chose a
    /// project-relative one; it reports what is missing and what is chosen nowhere, and the
    /// terminal command fails when anything is an error.
    func testCheckFindsMissingProgramsWhereTheHookRuns() async throws {
        let (service, root) = try library()
        let fm = FileManager.default
        let bin = root.appending(path: "bin")
        try fm.createDirectory(at: bin, withIntermediateDirectories: true)
        let tool = bin.appending(path: "fmt-tool")
        try "#!/bin/sh\n".write(to: tool, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        let (good, goodFolder) = try await project("good", in: root, service: service)
        let (bad, _) = try await project("bad", in: root, service: service)
        let script = goodFolder.appending(path: ".claude/hooks/check.sh")
        try fm.createDirectory(at: script.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "#!/bin/sh\n".write(to: script, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let onPath = try await service.saveHook(HookDefinition(name: "na-sciezce", event: "Stop", command: "fmt-tool --all"))
        let missing = try await service.saveHook(HookDefinition(name: "brak", event: "Stop", command: "nie-ma-takiego -x"))
        let absolute = try await service.saveHook(HookDefinition(name: "absolutna", event: "Stop", command: "\(tool.path) ."))
        let relative = try await service.saveHook(HookDefinition(name: "w-projekcie", event: "Stop", command: "$CLAUDE_PROJECT_DIR/.claude/hooks/check.sh"))
        _ = try await service.saveHook(HookDefinition(name: "luzem", event: "Stop", command: "echo hej"))
        for hook in [onPath, missing, absolute] { try await service.assign(.hook(hook.id), adding: [.project(good.id)], removing: []) }
        try await service.assign(.hook(relative.id), adding: [.project(good.id), .project(bad.id)], removing: [])

        let results = try await service.checkHooks(environment: ["PATH": bin.path, "HOME": root.path])
        let byName = Dictionary(uniqueKeysWithValues: results.map { ($0.hook, $0) })
        XCTAssertEqual(byName["na-sciezce"]?.problems, [])
        XCTAssertEqual(byName["absolutna"]?.problems, [])
        XCTAssertEqual(byName["brak"]?.problems.map(\.message), ["program nie-ma-takiego nie istnieje albo nie ma go w PATH"])
        XCTAssertEqual(byName["w-projekcie"]?.problems.map(\.message), ["bad: brak programu .claude/hooks/check.sh albo nie jest wykonywalny"], "w projekcie good skrypt jest")
        XCTAssertEqual(byName["luzem"]?.problems.map(\.severity), [.warning], "nieprzypisany; echo to polecenie powłoki")
        XCTAssertFalse(fm.fileExists(atPath: goodFolder.appending(path: ".claude/settings.local.json").path), "sprawdzenie niczego nie zapisuje")

        do {
            _ = try await AgentboxCommand.run(["hook", "check"], service: service, home: root, environment: ["PATH": bin.path, "HOME": root.path])
            XCTFail("błąd w hooku kończy polecenie niepowodzeniem")
        } catch let failure as AgentboxCommand.PartialFailure {
            XCTAssertTrue(failure.lines.contains("✗ brak"), failure.lines.joined(separator: "\n"))
            XCTAssertTrue(failure.lines.contains("✓ na-sciezce"))
        }
    }
}
