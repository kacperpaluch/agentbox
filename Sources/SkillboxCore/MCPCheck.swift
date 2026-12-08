import Foundation

/// What `mcp check` found for one server. An empty `problems` list means it is ready to use.
public struct MCPCheckResult: Codable, Hashable, Sendable {
    public struct Problem: Codable, Hashable, Sendable {
        public enum Severity: String, Codable, Sendable { case warning, error }
        public var severity: Severity
        public var message: String
    }
    public var server: String
    public var problems: [Problem]
    /// What the server answered when started, after `--live`.
    public var tools: MCPToolsReport?
    public var hasErrors: Bool { problems.contains { $0.severity == .error } }
}

extension SkillboxService {
    /// Checks every server without starting any of them: variables it reads, the program it runs,
    /// its address, where it is assigned and whether those projects' files are in sync.
    /// `environment` is the one the clients will see — the caller's own by default.
    public func checkMCP(environment: [String: String] = ProcessInfo.processInfo.environment) async throws -> [MCPCheckResult] {
        let servers = try await store.mcpConfiguration().servers
        let config = try await store.configuration()
        let fm = FileManager.default
        let path = (environment["PATH"] ?? "").split(separator: ":").map(String.init)
        var previews: [UUID: [MCPPreview]] = [:]
        var results: [MCPCheckResult] = []
        for server in servers.sorted(by: { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) {
            var problems: [MCPCheckResult.Problem] = []
            func fail(_ text: String) { problems.append(.init(severity: .error, message: text)) }
            func warn(_ text: String) { problems.append(.init(severity: .warning, message: text)) }
            if !server.enabled { warn("wyłączony — nie trafia do projektów") }
            for (key, variable) in server.environment.sorted(by: { $0.key < $1.key }) where (environment[variable] ?? "").isEmpty {
                fail("zmienna \(variable) (dla \(key)) nie jest ustawiona")
            }
            for (header, variable) in server.headers.sorted(by: { $0.key < $1.key }) where (environment[variable] ?? "").isEmpty {
                fail("zmienna \(variable) (nagłówek \(header)) nie jest ustawiona")
            }
            if server.transport == .stdio {
                let command = server.command
                let found = command.contains("/") ? fm.isExecutableFile(atPath: (command as NSString).expandingTildeInPath)
                    : path.contains { fm.isExecutableFile(atPath: "\($0)/\(command)") }
                if command.isEmpty { fail("brak polecenia") } else if !found { fail("program \(command) nie istnieje albo nie ma go w PATH") }
            } else if let url = URL(string: server.url), ["http", "https"].contains(url.scheme ?? "") {
                if url.query?.range(of: #"(?i)(key|token|secret|password)="#, options: .regularExpression) != nil {
                    warn("adres zawiera klucz w parametrze zapytania — trafi jawnie do plików projektów")
                }
            } else {
                fail("niepoprawny adres \(server.url)")
            }
            let users = config.resolvedProjects.filter { config.storedSelection(for: .project($0.id)).serverIDs.contains(server.id) }
            if users.isEmpty && !config.storedSelection(for: .global).serverIDs.contains(server.id) { warn("nieprzypisany do żadnego projektu") }
            for project in users where server.enabled {
                guard fm.fileExists(atPath: project.path) else { warn("\(project.name): brak folderu projektu"); continue }
                if previews[project.id] == nil {
                    do { previews[project.id] = try await previewMCP(projectID: project.id) } catch {
                        fail("\(project.name): \(error.localizedDescription)"); previews[project.id] = []; continue
                    }
                }
                let pending = previews[project.id]!.filter { $0.added.contains(server.name) || $0.edited.contains(server.name) }
                if !pending.isEmpty { warn("\(project.name): do synchronizacji (\(pending.map(\.tool.rawValue).joined(separator: ", ")))") }
            }
            results.append(MCPCheckResult(server: server.name, problems: problems))
        }
        return results
    }
}

extension SkillboxService {
    /// The live answers folded into the static results, one entry per server: a server that could
    /// not be asked is an error, and a tool that changed since it was accepted is a warning.
    public static func merging(live: [MCPToolsReport], into results: [MCPCheckResult]) -> [MCPCheckResult] {
        results.map { result in
            guard let report = live.first(where: { $0.server == result.server }) else { return result }
            var merged = result
            merged.tools = report
            if let error = report.error { merged.problems.append(.init(severity: .error, message: "na żywo: \(error)")) }
            if !report.changes.isEmpty {
                merged.problems.append(.init(severity: .warning, message: "narzędzia zmieniły się od ostatniego przyjęcia: \(report.changes.joined(separator: ", "))"))
            }
            return merged
        }
    }
}
