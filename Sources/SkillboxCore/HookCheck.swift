import Foundation

/// What `hook check` found for one hook. An empty `problems` list means its program is there.
public struct HookCheckResult: Codable, Hashable, Sendable {
    public var hook: String
    public var problems: [MCPCheckResult.Problem]
    public var hasErrors: Bool { problems.contains { $0.severity == .error } }
}

extension SkillboxService {
    /// Checks that each hook's program exists where it will run: on the `PATH` of `environment`, at
    /// its absolute path, or — for a path relative to the project, also through
    /// `$CLAUDE_PROJECT_DIR` — in every project that chose the hook. A missing program fails at
    /// every event without telling anyone; nothing here runs the command.
    public func checkHooks(environment: [String: String] = ProcessInfo.processInfo.environment) async throws -> [HookCheckResult] {
        let hooks = try await libraryHooks()
        let config = try await store.configuration()
        let fm = FileManager.default
        let path = (environment["PATH"] ?? "").split(separator: ":").map(String.init)
        let home = environment["HOME"] ?? fm.homeDirectoryForCurrentUser.path
        return hooks.map { hook in
            var problems: [MCPCheckResult.Problem] = []
            func fail(_ text: String) { problems.append(.init(severity: .error, message: text)) }
            func warn(_ text: String) { problems.append(.init(severity: .warning, message: text)) }
            let projects = config.resolvedProjects
                .filter { (config.storedSelection(for: .project($0.id)).hookIDs ?? []).contains(hook.id) }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            let global = (config.storedSelection(for: .global).hookIDs ?? []).contains(hook.id)
            if projects.isEmpty && !global { warn("nieprzypisany do żadnego projektu ani do Tego Maca") }
            switch Self.hookProgram(hook.command, home: home) {
            case nil: break
            case let .some(program) where program.hasPrefix("$CLAUDE_PROJECT_DIR/") || (!program.hasPrefix("/") && program.contains("/")):
                let relative = program.hasPrefix("$CLAUDE_PROJECT_DIR/") ? String(program.dropFirst("$CLAUDE_PROJECT_DIR/".count)) : program
                if global { warn("ścieżka \(relative) zależy od folderu, w którym działa klient — na Tym Macu nie da się jej sprawdzić") }
                for project in projects where fm.fileExists(atPath: project.path) {
                    let file = URL(fileURLWithPath: project.path).appending(path: relative).path
                    if !fm.isExecutableFile(atPath: file) { fail("\(project.name): brak programu \(relative) albo nie jest wykonywalny") }
                }
            case let .some(program) where program.hasPrefix("/"):
                if !fm.isExecutableFile(atPath: program) { fail("program \(program) nie istnieje albo nie jest wykonywalny") }
            case let .some(program):
                if !path.contains(where: { fm.isExecutableFile(atPath: "\($0)/\(program)") }) { fail("program \(program) nie istnieje albo nie ma go w PATH") }
            }
            return HookCheckResult(hook: hook.name, problems: problems)
        }
    }

    /// The program a hook's command starts, with `~` and `$HOME` expanded and
    /// `$CLAUDE_PROJECT_DIR` kept for the caller. `nil` when that cannot be told without running a
    /// shell: a shell keyword or builtin, or a program named by another variable or substitution.
    // shortcut: splits on whitespace, so a quoted program path with spaces is read only up to the
    // first space; parse shell quoting properly if such hooks show up.
    static func hookProgram(_ command: String, home: String) -> String? {
        let words = command.split(whereSeparator: \.isWhitespace).map(String.init)
        // `VAR=value program …` sets a variable for the program that follows.
        guard var program = words.first(where: { $0.range(of: #"^[A-Za-z_][A-Za-z0-9_]*="#, options: .regularExpression) == nil }) else { return nil }
        // `"$CLAUDE_PROJECT_DIR"/x.sh` is how Claude's documentation quotes a project script.
        program = program.replacingOccurrences(of: "\"", with: "").replacingOccurrences(of: "'", with: "")
        for prefix in ["${CLAUDE_PROJECT_DIR}", "$CLAUDE_PROJECT_DIR"] where program.hasPrefix(prefix) {
            program = "$CLAUDE_PROJECT_DIR" + program.dropFirst(prefix.count)
        }
        for prefix in ["~", "${HOME}", "$HOME"] where program == prefix || program.hasPrefix(prefix + "/") {
            program = home + program.dropFirst(prefix.count)
        }
        let builtins: Set<String> = ["!", "[", "[[", "{", "(", ".", ":", "builtin", "case", "cd", "command", "echo", "eval", "exec", "exit", "export", "false", "for", "if", "printf", "read", "set", "source", "test", "true", "while"]
        if builtins.contains(program) { return nil }
        if program.hasPrefix("$CLAUDE_PROJECT_DIR/") { return program }
        if program.contains("$") || program.contains("`") || program.contains("(") { return nil }
        return program
    }
}
