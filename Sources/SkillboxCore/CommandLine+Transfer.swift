import Foundation

extension AgentboxCommand {
    /// The selection flags shared by `export` and `import`; `nil` when none was given.
    private static func transferSelection(_ args: [String]) -> LibraryTransferSelection? {
        let names = ["--skills", "--servers", "--docs", "--plugins", "--hooks"]
        guard names.contains(where: { option($0, in: args) != nil }) else { return nil }
        return LibraryTransferSelection(skills: csv("--skills", in: args), servers: csv("--servers", in: args), docs: csv("--docs", in: args), plugins: csv("--plugins", in: args), hooks: csv("--hooks", in: args))
    }

    /// `Ustawienia → Backup i odzyskiwanie → Eksportuj…` from the terminal. Everything has to be asked
    /// for — by name or with `--all` — because the file carries MCP tokens in plain text.
    static func export(_ rest: [String], service: SkillboxService, args: [String]) async throws -> [String] {
        guard let path = rest.first, !path.hasPrefix("--") else { throw UsageError(usage("export")) }
        let destination = URL(fileURLWithPath: path).standardizedFileURL
        guard !FileManager.default.fileExists(atPath: destination.path) else { throw SkillboxError.invalidInput("plik \(destination.path) już istnieje — podaj inną nazwę") }
        let selection: LibraryTransferSelection
        if let chosen = transferSelection(args) { selection = chosen }
        else if args.contains("--all") {
            let catalog = try await service.store.catalog()
            selection = LibraryTransferSelection(skills: catalog.skills.map(\.id), servers: try await service.mcpConfiguration().servers.map(\.name), docs: try await service.docsConfiguration().docs.map(\.id), plugins: (catalog.claudePlugins ?? []).map(\.name), hooks: (catalog.hooks ?? []).map(\.name))
        } else { throw UsageError(usage("export")) }
        try await service.exportLibrary(selection, to: destination, applicationVersion: "CLI")
        let counts = [PolishNoun.skill(selection.skills.count), PolishNoun.server(selection.servers.count), PolishNoun.document(selection.docs.count), PolishNoun.plugin(selection.plugins.count), PolishNoun.hook(selection.hooks.count)]
        var lines = ["Wyeksportowano do \(destination.path): \(counts.joined(separator: ", "))"]
        if !selection.servers.isEmpty { lines.append("Uwaga: plik zawiera wartości MCP (także tokeny) zwykłym tekstem — przenieś go bezpośrednio i usuń po imporcie.") }
        return lines
    }

    static func importExport(_ rest: [String], service: SkillboxService, args: [String]) async throws -> [String] {
        guard let path = rest.first, !path.hasPrefix("--") else { throw UsageError(usage("import")) }
        let dryRun = args.contains("--dry-run")
        let result = try await service.importLibrary(from: URL(fileURLWithPath: path), selection: transferSelection(args), replacingExisting: args.contains("--replace"), dryRun: dryRun)
        let lines = (dryRun ? ["Podgląd importu — nic nie zapisano:"] : [])
            + result.added.map { "+ \($0.kind.label) \($0.name)" }
            + result.replaced.map { "~ \($0.kind.label) \($0.name) (zastąpiony)" }
            + result.skipped.map { "= \($0.kind.label) \($0.name) (już jest w bibliotece — pominięto, --replace zastępuje)" }
        return lines.isEmpty || lines == ["Podgląd importu — nic nie zapisano:"] ? lines + ["Plik eksportu nie zawiera nic do zaimportowania"] : lines
    }
}
