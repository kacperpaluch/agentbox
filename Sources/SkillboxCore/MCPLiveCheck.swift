import CryptoKit
import Foundation

/// What one server answered when it was started and asked for its tools.
public struct MCPToolsReport: Codable, Hashable, Sendable {
    public var server: String
    public var tools: [String] = []
    /// Estimated tokens of the tool definitions, which a client loads into every session.
    public var tokens = 0
    /// Differences from the definitions recorded earlier: `+name`, `-name`, `~name` (changed).
    public var changes: [String] = []
    /// Set when the server could not be asked; the other fields are then empty.
    public var error: String?
}

/// Tool definitions as last accepted, per server and tool: a digest of each definition. A server
/// that later changes what a tool says it does shows up as `~tool` instead of passing unnoticed.
struct MCPToolsBaseline: Codable {
    var servers: [String: [String: String]] = [:]
}

extension SkillboxService {
    /// `mcp-tools.json` in the library: tool definitions are not secrets, and the file is outside
    /// the Git allow-list like everything else that describes this Mac.
    var mcpToolsBaselineURL: URL { store.root.appending(path: "mcp-tools.json") }

    /// Starts every enabled STDIO server and calls every HTTP one, asking each for its tools.
    /// The first answer of a server becomes its baseline; later ones are compared with it, and
    /// `acceptingTools` records them as the new baseline. `environment` supplies `${VAR}` values
    /// and the `PATH` a STDIO command is looked up in — the caller's own by default.
    public func checkMCPLive(environment: [String: String] = ProcessInfo.processInfo.environment, acceptingTools: Bool = false, timeout: TimeInterval = 30) async throws -> [MCPToolsReport] {
        let servers = try await store.mcpConfiguration().servers.filter(\.enabled)
        let secrets = try await store.secrets()
        var baseline = try readToolsBaseline()
        var changedBaseline = false
        var reports: [MCPToolsReport] = []
        for server in servers.sorted(by: { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) {
            var report = MCPToolsReport(server: server.name)
            do {
                var variables: [String: String] = [:], headers: [String: String] = [:]
                for field in Self.managedFields(of: server, secrets: secrets) {
                    let value = try Self.resolved(field.value, environment: environment)
                    if field.location == .environment { variables[field.key] = value } else { headers[field.key] = value }
                }
                let tools: [[String: Any]]
                switch server.transport {
                case .stdio:
                    tools = try MCPClient.stdioTools(command: server.command, arguments: server.arguments, environment: environment.merging(variables) { _, new in new }, timeout: timeout)
                case .http:
                    tools = try await MCPClient.httpTools(url: server.url, headers: headers, timeout: timeout)
                case .sse:
                    throw SkillboxError.invalidInput("serwer SSE — sprawdzenie na żywo obsługuje STDIO i HTTP")
                }
                var digests: [String: String] = [:], size = 0
                for tool in tools {
                    let data = try JSONSerialization.data(withJSONObject: tool, options: [.sortedKeys])
                    size += data.count
                    digests[tool["name"] as? String ?? "?"] = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                }
                report.tools = digests.keys.sorted()
                report.tokens = size / 4
                if let known = baseline.servers[server.name], !acceptingTools {
                    report.changes = Set(known.keys).union(digests.keys).sorted().compactMap { name in
                        switch (known[name], digests[name]) {
                        case (nil, _): "+\(name)"
                        case (_, nil): "-\(name)"
                        case let (old?, new?) where old != new: "~\(name)"
                        default: nil
                        }
                    }
                } else if baseline.servers[server.name] != digests {
                    baseline.servers[server.name] = digests
                    changedBaseline = true
                }
            } catch { report.error = error.localizedDescription }
            reports.append(report)
        }
        if changedBaseline { try writeToolsBaseline(baseline) }
        return reports
    }

    private func readToolsBaseline() throws -> MCPToolsBaseline {
        guard FileManager.default.fileExists(atPath: mcpToolsBaselineURL.path) else { return MCPToolsBaseline() }
        do { return try JSONDecoder().decode(MCPToolsBaseline.self, from: Data(contentsOf: mcpToolsBaselineURL)) }
        catch { throw SkillboxError.invalidInput("nie można odczytać \(mcpToolsBaselineURL.path): \(error.localizedDescription) — popraw albo usuń ten plik") }
    }

    private func writeToolsBaseline(_ baseline: MCPToolsBaseline) throws {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(baseline).write(to: mcpToolsBaselineURL, options: .atomic)
    }

    /// `${VAR}` replaced with the variable's value; a variable that is not set is an error, not an empty value.
    static func resolved(_ value: String, environment: [String: String]) throws -> String {
        var result = value
        for match in value.matches(of: /\$\{([A-Za-z_][A-Za-z0-9_]*)\}/).reversed() {
            let name = String(match.output.1)
            guard let replacement = environment[name], !replacement.isEmpty else { throw SkillboxError.invalidInput("zmienna \(name) nie jest ustawiona") }
            result.replaceSubrange(match.range, with: replacement)
        }
        return result
    }

    /// The environment a login shell sets up — the `PATH` with Homebrew and the variables from
    /// `~/.zprofile` that the clients started from a terminal see. A window started from Finder
    /// gets almost none of it, and would report every `npx` server as missing.
    public static func loginShellEnvironment() throws -> [String: String] {
        let result = try ProcessRunner.execute("/bin/zsh", ["-l", "-c", "/usr/bin/env -0"], environment: ProcessInfo.processInfo.environment, timeout: 15)
        guard result.status == 0 else { throw SkillboxError.commandFailed("nie można odczytać środowiska powłoki: \(String(decoding: result.output, as: UTF8.self))") }
        var environment: [String: String] = [:]
        for entry in result.output.split(separator: 0) {
            let text = String(decoding: entry, as: UTF8.self)
            guard let equals = text.firstIndex(of: "=") else { continue }
            environment[String(text[..<equals])] = String(text[text.index(after: equals)...])
        }
        return environment
    }
}

/// The few JSON-RPC messages it takes to learn a server's tools: `initialize`, the
/// `notifications/initialized` that must follow it, and `tools/list` page by page.
enum MCPClient {
    static var initialize: [String: Any] { [
        "protocolVersion": "2025-06-18", "capabilities": [String: Any](),
        "clientInfo": ["name": "agentbox", "version": "1"]
    ] }

    static func request(_ id: Int, _ method: String, _ params: [String: Any]) -> [String: Any] {
        ["jsonrpc": "2.0", "id": id, "method": method, "params": params]
    }

    /// The `result` of a response, or the server's error as an error.
    static func result(of message: [String: Any]) throws -> [String: Any] {
        if let error = message["error"] as? [String: Any] { throw SkillboxError.commandFailed("serwer odpowiedział błędem: \(error["message"] as? String ?? "\(error)")") }
        return message["result"] as? [String: Any] ?? [:]
    }

    static func stdioTools(command: String, arguments: [String], environment: [String: String], timeout: TimeInterval) throws -> [[String: Any]] {
        guard !command.isEmpty else { throw SkillboxError.invalidInput("brak polecenia") }
        let process = Process()
        // `env` finds the program in the PATH given, the way a client's shell would.
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [command] + arguments
        process.environment = environment
        let input = Pipe(), output = Pipe()
        process.standardInput = input; process.standardOutput = output; process.standardError = FileHandle.nullDevice
        let reader = LineReader(output.fileHandleForReading)
        try process.run()
        defer {
            try? input.fileHandleForWriting.close()
            if process.isRunning { process.terminate() }
            reader.stop()
        }
        let deadline = Date.now.addingTimeInterval(timeout)
        func send(_ message: [String: Any]) throws {
            var data = try JSONSerialization.data(withJSONObject: message); data.append(0x0A)
            try input.fileHandleForWriting.write(contentsOf: data)
        }
        func answer(_ id: Int) throws -> [String: Any] {
            while let line = reader.next(until: deadline) {
                guard let message = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
                if message["id"] as? Int == id { return try result(of: message) }
            }
            throw SkillboxError.commandFailed(process.isRunning ? "serwer nie odpowiedział w \(Int(timeout)) s" : "serwer zakończył działanie (kod \(process.terminationStatus)) przed odpowiedzią")
        }
        try send(request(1, "initialize", initialize))
        _ = try answer(1)
        try send(["jsonrpc": "2.0", "method": "notifications/initialized"])
        var tools: [[String: Any]] = [], cursor: String?, id = 2
        repeat {
            try send(request(id, "tools/list", cursor.map { ["cursor": $0] } ?? [:]))
            let page = try answer(id)
            tools += page["tools"] as? [[String: Any]] ?? []
            cursor = page["nextCursor"] as? String
            id += 1
        } while cursor != nil && id < 50
        return tools
    }

    static func httpTools(url: String, headers: [String: String], timeout: TimeInterval) async throws -> [[String: Any]] {
        guard let endpoint = URL(string: url), ["http", "https"].contains(endpoint.scheme?.lowercased() ?? "") else { throw SkillboxError.invalidInput("niepoprawny adres \(url)") }
        var session: String?
        func post(_ message: [String: Any]) async throws -> [String: Any]? {
            var request = URLRequest(url: endpoint, timeoutInterval: timeout)
            request.httpMethod = "POST"
            request.httpBody = try JSONSerialization.data(withJSONObject: message)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
            if let session { request.setValue(session, forHTTPHeaderField: "Mcp-Session-Id") }
            for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
            let (data, response) = try await URLSession.shared.data(for: request)
            let http = response as? HTTPURLResponse
            if let id = http?.value(forHTTPHeaderField: "Mcp-Session-Id") { session = id }
            switch http?.statusCode ?? 0 {
            case 200..<300: break
            case 401, 403: throw SkillboxError.commandFailed("serwer wymaga logowania (HTTP \(http!.statusCode)) — OAuth przeprowadza klient, nie Agentbox")
            default: throw SkillboxError.commandFailed("HTTP \(http?.statusCode ?? 0)")
            }
            guard let id = message["id"] as? Int else { return nil }
            // A streamable HTTP server may answer with an event stream instead of plain JSON.
            let bodies = (http?.value(forHTTPHeaderField: "Content-Type") ?? "").contains("text/event-stream")
                ? String(decoding: data, as: UTF8.self).split(separator: "\n").filter { $0.hasPrefix("data:") }.map { Data($0.dropFirst(5).utf8) }
                : [data]
            for body in bodies {
                if let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any], object["id"] as? Int == id { return try result(of: object) }
            }
            throw SkillboxError.commandFailed("brak odpowiedzi na \(message["method"] as? String ?? "zapytanie")")
        }
        _ = try await post(request(1, "initialize", initialize))
        _ = try await post(["jsonrpc": "2.0", "method": "notifications/initialized"])
        var tools: [[String: Any]] = [], cursor: String?, id = 2
        repeat {
            let page = try await post(request(id, "tools/list", cursor.map { ["cursor": $0] } ?? [:])) ?? [:]
            tools += page["tools"] as? [[String: Any]] ?? []
            cursor = page["nextCursor"] as? String
            id += 1
        } while cursor != nil && id < 50
        return tools
    }
}

/// Lines from a pipe, waited for with a deadline. A server that never answers must not hold the
/// service actor beyond the timeout.
final class LineReader: @unchecked Sendable {
    private let handle: FileHandle
    private let lock = NSLock()
    private let arrived = DispatchSemaphore(value: 0)
    private var buffer = Data()
    private var closed = false

    init(_ handle: FileHandle) {
        self.handle = handle
        handle.readabilityHandler = { [weak self] file in
            let data = file.availableData
            guard let self else { return }
            self.lock.lock()
            if data.isEmpty { self.closed = true; file.readabilityHandler = nil } else { self.buffer.append(data) }
            self.lock.unlock()
            self.arrived.signal()
        }
    }

    func stop() { handle.readabilityHandler = nil }

    /// The next complete line, or nil once the deadline passes or the pipe closes empty-handed.
    func next(until deadline: Date) -> Data? {
        while true {
            lock.lock()
            if let newline = buffer.firstIndex(of: 0x0A) {
                let line = buffer[buffer.startIndex..<newline]
                buffer.removeSubrange(buffer.startIndex...newline)
                lock.unlock()
                return Data(line)
            }
            let done = closed
            lock.unlock()
            if done { return nil }
            let remaining = deadline.timeIntervalSinceNow
            if remaining <= 0 || arrived.wait(timeout: .now() + remaining) == .timedOut { return nil }
        }
    }
}
