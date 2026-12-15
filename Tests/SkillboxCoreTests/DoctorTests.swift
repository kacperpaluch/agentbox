import XCTest
@testable import SkillboxCore

final class DoctorTests: AgentboxTestCase {
    private let fm = FileManager.default

    private func write(_ text: String, to url: URL) throws {
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    /// A home with one leftover of every kind next to things that must not be reported.
    private func makeHome() throws -> (home: URL, kept: URL, gone: String) {
        let home = fm.temporaryDirectory.appending(path: UUID().uuidString)
        let kept = home.appending(path: "kept")
        try fm.createDirectory(at: kept, withIntermediateDirectories: true)
        let gone = home.appending(path: "gone").path
        try write(#"{"projects":{"\#(kept.path)":{},"\#(gone)":{}}}"#, to: home.appending(path: ".claude.json"))
        try write("model = \"x\"\n[projects.\"\(kept.path)\"]\ntrust_level = \"trusted\"\n[projects.'\(gone)']\ntrust_level = \"trusted\"\n", to: home.appending(path: ".codex/config.toml"))
        let plugins = home.appending(path: ".claude/plugins")
        try write(#"{"version":2,"plugins":{"a@m1":[{"scope":"project","projectPath":"\#(gone)"},{"scope":"project","projectPath":"\#(kept.path)"}],"b@m2":[{"scope":"user"}]}}"#, to: plugins.appending(path: "installed_plugins.json"))
        try write(#"{"m1":{},"m2":{},"m3":{},"claude-plugins-official":{}}"#, to: plugins.appending(path: "known_marketplaces.json"))
        for name in ["a-m1", "b-m2", "old-m9"] { try fm.createDirectory(at: plugins.appending(path: "data/\(name)"), withIntermediateDirectories: true) }
        for file in [".claude/settings.json", ".claude/settings.json.bak", ".codex/config.toml.ccr-1", ".claude.json.ccr-original-missing", ".claude.json.backup"] {
            try write("{}", to: home.appending(path: file))
        }
        return (home, kept, gone)
    }

    func testTheReportNamesEveryLeftoverAndNothingInUse() throws {
        let (home, _, gone) = try makeHome()

        let report = try SkillboxService.doctor(home: home)

        XCTAssertEqual(report.claudeProjects, [gone])
        XCTAssertEqual(report.codexProjects, [gone])
        XCTAssertEqual(report.orphanPlugins, [.init(plugin: "a@m1", project: gone)])
        XCTAssertEqual(report.unusedMarketplaces, ["m3"])
        XCTAssertEqual(report.orphanPluginData, [home.appending(path: ".claude/plugins/data/old-m9").path])
        XCTAssertEqual(report.backupCopies, [".claude.json.ccr-original-missing", ".claude/settings.json.bak", ".codex/config.toml.ccr-1"].map { home.appending(path: $0).path }.sorted())
    }

    func testAnUnreadableClientFileIsAnErrorNotACleanReport() throws {
        let home = fm.temporaryDirectory.appending(path: UUID().uuidString)
        try write("{ nie JSON", to: home.appending(path: ".claude.json"))
        XCTAssertThrowsError(try SkillboxService.doctor(home: home))
    }

    /// Only the clients' own commands run, and a project on an external disk is never purged.
    func testFixRunsOnlyClaudesOwnCommands() async throws {
        let (home, _, gone) = try makeHome()
        try write(#"{"projects":{"\#(gone)":{},"/Volumes/Dysk/projekt":{}}}"#, to: home.appending(path: ".claude.json"))
        let log = home.appending(path: "claude.log"), script = home.appending(path: "claude")
        try write("#!/bin/sh\necho \"$*\" >> '\(log.path)'\n", to: script)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        let service = try SkillboxService(root: home.appending(path: "data"), claudeHome: home, claude: script.path)

        let result = try await service.doctorFix(home: home)

        XCTAssertTrue(result.failed.isEmpty)
        XCTAssertEqual(try String(contentsOf: log, encoding: .utf8), "purge \(gone) --yes\nplugin marketplace remove m3\n")
        XCTAssertTrue(fm.fileExists(atPath: home.appending(path: ".claude/settings.json.bak").path), "kopie zostają do decyzji użytkownika")
    }
}
