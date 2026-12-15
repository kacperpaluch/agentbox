import Foundation

/// Moving one value the user names out of `mcp.json` into an environment file, so project files get
/// `${VARIABLE}` instead of the token. Never automatic: deciding what is a secret is the user's call
/// (`AGENTS.md`), and this only carries out that decision.
extension SkillboxService {
    public struct MovedValue: Sendable { public let variable: String; public let file: URL }

    public static func mcpEnvironmentFile(home: URL) -> URL { home.appending(path: ".config/agentbox/mcp.env") }

    /// The line that makes the file's variables visible to clients started from a shell.
    public static func mcpEnvironmentLoadLine(home: URL) -> String {
        let path = mcpEnvironmentFile(home: home).path.replacingOccurrences(of: home.path, with: "$HOME")
        return "[ -f \"\(path)\" ] && . \"\(path)\""
    }

    public static func environmentName(_ raw: String) -> String {
        let upper = raw.uppercased().map { $0.isLetter || $0.isNumber ? $0 : "_" }
        let name = String(upper).replacingOccurrences(of: "__", with: "_")
        return name.first?.isNumber == true ? "_" + name : name
    }

    public static func losesVibeSupport(_ server: MCPServer, moving field: MCPManagedField) -> Bool {
        guard MCPRenderer.vibeSupports(server) else { return false }
        var preview = server
        switch field.location {
        case .environment: preview.environment[field.key] = environmentName(field.key)
        case .header: preview.headers[field.key] = environmentName(field.key)
        }
        return !MCPRenderer.vibeSupports(preview)
    }

    /// `key` is an environment variable or an HTTP header of `serverName` that holds a value now.
    /// An `Authorization` header must be `Bearer <token>`: that is the only form the clients can
    /// rebuild from a variable.
    @discardableResult
    public func moveMCPValueToEnvironment(serverName: String, key: String, variable: String? = nil, expected: MCPServer? = nil, home: URL = FileManager.default.homeDirectoryForCurrentUser) async throws -> MovedValue {
        var config = try await store.mcpConfiguration()
        guard let index = config.servers.firstIndex(where: { $0.name == serverName }) else { throw SkillboxError.mcpConflict("serwer MCP nie istnieje: \(serverName)") }
        var server = config.servers[index]
        if let expected, expected != server { throw SkillboxError.mcpConflict("serwer zmienił się. Otwórz edytor ponownie.") }
        if server.literalEnvironment?[key] != nil && server.literalHeaders?.keys.contains(where: { $0.caseInsensitiveCompare(key) == .orderedSame }) == true {
            throw SkillboxError.mcpConflict("zmienna i nagłówek mają tę samą nazwę. Rozróżnij je przed przeniesieniem.")
        }
        let name: String, value: String
        if let literal = server.literalEnvironment?[key] {
            name = variable ?? Self.environmentName(key); value = literal
            server.literalEnvironment?.removeValue(forKey: key); server.environment[key] = name
        } else if let headerKey = server.literalHeaders?.keys.first(where: { $0.caseInsensitiveCompare(key) == .orderedSame }), let literal = server.literalHeaders?[headerKey] {
            name = variable ?? Self.environmentName("\(server.name)_\(headerKey)")
            if headerKey.lowercased() == "authorization" {
                guard literal.lowercased().hasPrefix("bearer ") else { throw SkillboxError.invalidInput("nagłówek Authorization musi mieć postać `Bearer <token>`, żeby klienci mogli go odtworzyć ze zmiennej") }
                value = String(literal.dropFirst("Bearer ".count))
            } else { value = literal }
            server.literalHeaders?.removeValue(forKey: headerKey); server.headers[headerKey] = name
        } else if server.environment[key] != nil || server.headers.keys.contains(where: { $0.caseInsensitiveCompare(key) == .orderedSame }) {
            throw SkillboxError.invalidInput("\(key) w \(serverName) już jest odwołaniem do zmiennej")
        } else {
            throw SkillboxError.invalidInput("\(serverName) nie ma zmiennej ani nagłówka \(key)")
        }
        guard name.range(of: #"^[A-Za-z_][A-Za-z0-9_]*$"#, options: .regularExpression) != nil else { throw SkillboxError.invalidInput("niepoprawna nazwa zmiennej. Użyj liter A–Z, a–z, cyfr i podkreślenia. Nie zaczynaj od cyfry.") }
        if server.literalEnvironment?.isEmpty == true { server.literalEnvironment = nil }
        if server.literalHeaders?.isEmpty == true { server.literalHeaders = nil }

        // The file first, then the library: a failed save puts the file back as it was.
        let file = Self.mcpEnvironmentFile(home: home)
        let fm = FileManager.default
        let previous = fm.fileExists(atPath: file.path) ? try Self.existingText(at: file) : nil
        var lines = (previous ?? "# Zmienne serwerów MCP dla Agentboxa. Załaduj z ~/.zshenv:\n# \(Self.mcpEnvironmentLoadLine(home: home))\n")
            .split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if lines.last == "" { lines.removeLast() }
        let quoted = "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let entry = "export \(name)=\(quoted)"
        if let existing = lines.firstIndex(where: { $0.hasPrefix("export \(name)=") }) {
            guard lines[existing] == entry else { throw SkillboxError.invalidInput("zmienna \(name) jest już w \(file.path) z inną wartością — podaj inną nazwę przez --var") }
        } else { lines.append(entry) }
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try SkillboxStore.writeData(Data((lines.joined(separator: "\n") + "\n").utf8), to: file, restricted: true)
        config.servers[index] = server
        do { try await store.save(config) } catch {
            var report = RollbackReport()
            report.attempt(file.lastPathComponent) {
                if let previous { try SkillboxStore.writeData(Data(previous.utf8), to: file, restricted: true) } else { try fm.removeItem(at: file) }
            }
            throw report.error(after: error, keeping: nil)
        }
        return MovedValue(variable: name, file: file)
    }
}
