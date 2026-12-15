import Foundation

extension AgentboxCommand {
    /// A report on the clients' own configuration, not on the library. `--fix` only runs the clients'
    /// own commands; everything else stays a list for the user to decide on.
    static func doctor(service: SkillboxService, args: [String], home: URL, environment: [String: String]) async throws -> [String] {
        if args.contains("--fix") {
            try SkillboxService.requireUserDirectoriesWritable(libraryOverridden: environment["SKILLBOX_HOME"] != nil)
            let result = try await service.doctorFix(home: home)
            let lines = result.done + result.failed.map { "✗ \($0.item) — \($0.reason)" }
            guard result.failed.isEmpty else { throw PartialFailure(lines: lines, errorDescription: "nie usunięto: \(result.failed.count)") }
            return lines.isEmpty ? ["Nie ma nic do usunięcia przez Claude Code."] : lines
        }
        let report = try SkillboxService.doctor(home: home)
        if wantsJSON(args) { return try json(report) }
        guard !report.isEmpty else { return ["Nie znaleziono pozostałości w konfiguracji Claude Code, Codex i OpenCode."] }
        var lines: [String] = []
        func section(_ title: String, _ items: [String]) {
            guard !items.isEmpty else { return }
            lines.append("\(title) (\(items.count)):")
            lines += items.map { "  \($0)" }
        }
        section("Claude Code — projekty bez folderu w ~/.claude.json", report.claudeProjects)
        section("Codex — projekty bez folderu w ~/.codex/config.toml (usuń ręcznie)", report.codexProjects)
        section("Pluginy Claude zainstalowane dla folderu, którego już nie ma (Claude Code nie może ich odinstalować)", report.orphanPlugins.map { "\($0.plugin)\t\($0.project)" })
        section("Marketplace'y Claude bez zainstalowanego pluginu", report.unusedMarketplaces)
        section("Dane pluginów, których nie ma (usuń ręcznie)", report.orphanPluginData)
        section("Stare kopie plików konfiguracji (usuń ręcznie)", report.backupCopies)
        if !report.claudeProjects.isEmpty || !report.unusedMarketplaces.isEmpty {
            lines.append("agentbox doctor --fix usunie przez Claude Code projekty bez folderu (claude purge — także ich transkrypcje) i marketplace'y bez pluginów (claude plugin marketplace remove).")
        }
        return lines
    }
}
