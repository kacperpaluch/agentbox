import Foundation

/// The one list of commands. Help for a group, help for a single command and the zsh completion
/// are all generated from it, so they cannot drift apart the way three hand-written usage strings
/// did — or fall behind the window, which is what left the CLI without half its settings.
extension AgentboxCommand {
    struct CommandSpec {
        let path: [String]
        let arguments: String
        let summary: String
        init(_ path: String, _ arguments: String, _ summary: String) {
            self.path = path.split(separator: " ").map(String.init); self.arguments = arguments; self.summary = summary
        }
        init(_ path: String, _ summary: String) { self.init(path, "", summary) }
        var usage: String { (["agentbox"] + path + (arguments.isEmpty ? [] : [arguments])).joined(separator: " ") }
        /// Every `--option` the command takes, read from its own usage line.
        var options: [String] {
            let matches = arguments.matches(of: /--[a-z][a-z-]*/).map { String($0.output) }
            return matches.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
        }
    }

    static let selectionOptions = "[--skills a,b] [--servers a,b] [--docs a] [--plugins a,b] [--hooks a,b]"
    static let selectionChanges = "[--add-skills a,b] [--remove-skills a,b] [--add-servers a,b] [--remove-servers a,b] [--add-plugins a,b] [--remove-plugins a,b] [--add-hooks a,b] [--remove-hooks a,b]"

    static let groups: [(name: String, summary: String)] = [
        ("project", "projekty i foldery nadrzędne"),
        ("sync", "synchronizacja projektów i Tego Maca"),
        ("global", "zmiany w skillach Tego Maca"),
        ("mcp", "serwery MCP"),
        ("docs", "dokumenty (AGENTS.md)"),
        ("plugin", "pluginy Claude Code"),
        ("hook", "hooki Claude Code i Codex"),
        ("trash", "kosz usuniętych skilli"),
        ("git", "Git biblioteki — skille i dokumenty na innym komputerze"),
        ("backup", "pełne backupy biblioteki"),
        ("snapshot", "snapshoty metadanych biblioteki"),
        ("library", "folder biblioteki")
    ]

    static let commands: [CommandSpec] = [
        CommandSpec("list", "[--json]", "Skille w bibliotece: identyfikator, tagi, źródło"),
        CommandSpec("add", "<folder|git-url> [--path podfolder] [--branch main] [--id nazwa]", "Dodaje skill z dysku albo wszystkie skille z repozytorium Git"),
        CommandSpec("new", "<id> [--name x] [--description y] [--tags a,b] [--file plik|-]", "Tworzy skill w bibliotece"),
        CommandSpec("edit", "<skill> --file plik|-", "Zastępuje SKILL.md skilla; w skillu z Git aktualizacja scali zmianę ze źródłem"),
        CommandSpec("attach", "<skill> <plik|folder...> [--replace]", "Dodaje pliki i foldery do skilla"),
        CommandSpec("files", "<skill>", "Pliki dodatkowe skilla: ścieżka, rozmiar, wykonywalność"),
        CommandSpec("tag", "<skill> <tag...>", "Zastępuje tagi skilla"),
        CommandSpec("tags", "[rename <stary> <nowy>]", "Tagi z liczbą użyć; rename zmienia nazwę wszędzie naraz"),
        CommandSpec("update", "<skill|--all> [--dry-run] [--overwrite] [--accept-audit]", "Aktualizuje skille, scalając zmiany z biblioteki ze źródłem; --dry-run pokazuje różnice, audyt i nowe skille w repozytoriach"),
        CommandSpec("delete", "<skill...>", "Usuwa skille z biblioteki i ich przypisania; skille są w koszu 7 dni"),
        CommandSpec("assign", "<skill|mcp|doc|plugin|hook> <id lub nazwa> [--add a,b] [--remove c,d] [--global on|off] [--replace]", "Zmienia przypisania elementu bez synchronizacji. --replace pozwala zastąpić inny dokument"),
        CommandSpec("usage", "<skill>", "Gdzie skill faktycznie trafia"),
        CommandSpec("adopt-library", "[--yes]", "Dodaje do katalogu foldery skilli zapisane wprost w bibliotece"),
        CommandSpec("tools", "[set claude,codex,opencode,vibe] [--clean]", "Klienci używani na tym Macu; --clean usuwa z projektów pliki wyłączonych"),
        CommandSpec("refresh", "Aktualizacje skilli, pełny backup i synchronizacja wszystkich projektów"),
        CommandSpec("export", "<plik.zip> [--all] [--skills a,b] [--servers a,b] [--docs a,b] [--plugins a,b] [--hooks a,b]", "Zapisuje wybrane skille, serwery MCP, dokumenty, pluginy i hooki do jednego pliku; wartości MCP wprost"),
        CommandSpec("import", "<plik.zip> [--skills a,b] [--servers a,b] [--docs a,b] [--plugins a,b] [--hooks a,b] [--replace] [--dry-run]", "Dodaje zawartość pliku eksportu; to, co już jest w bibliotece, pomija, chyba że --replace"),
        CommandSpec("analyze", "[projekt] [--days 30] [--json]", "Koszt kontekstu skilli, budżet listy Claude Code i użycie z logów Claude Code i Codex"),
        CommandSpec("audit", "[skill...] [--json]", "Szuka w skillach groźnych wzorców: skrypty z sieci, ukryte znaki, czytanie kluczy"),
        CommandSpec("lint", "[skill...] [--json]", "Jakość SKILL.md: nazwa, opis i to, kiedy użyć, długość, ukryte pliki"),
        CommandSpec("doctor", "[--fix] [--json]", "Pozostałości w konfiguracji Claude Code, Codex i OpenCode; --fix usuwa przez Claude Code projekty bez folderu i nieużywane marketplace'y"),
        CommandSpec("builtin-skill", "[--replace]", "Dodaje albo odświeża w bibliotece skill agentbox do pracy z Agentboxem z rozmowy"),
        CommandSpec("completion", "zsh", "Skrypt podpowiadania komend dla zsh"),

        CommandSpec("project list", "[--json]", "Projekty: nazwa, folder, narzędzia"),
        CommandSpec("project status", "[--json]", "Stan każdego projektu względem biblioteki"),
        CommandSpec("project explain", "<projekt>", "Co Agentbox wybrał dla projektu i dlaczego"),
        CommandSpec("project add", "<nazwa> <folder>", "Dodaje projekt z pustym wyborem"),
        CommandSpec("project set", "<projekt...> [--name x] [--path folder] [--gitignore on|off] \(selectionOptions) \(selectionChanges)", "Zmienia projekty; tylko podane opcje, kilka nazw to edycja zbiorcza"),
        CommandSpec("project adopt", "<projekt> [--yes]", "Kopiuje do biblioteki niezarządzane skille z projektu"),
        CommandSpec("project adopt-changes", "<projekt> [--yes]", "Przejmuje do biblioteki zarządzane skille zmienione w projekcie"),
        CommandSpec("project unsync", "<projekt>", "Usuwa z folderu projektu pliki zapisane przez Agentbox"),
        CommandSpec("project remove", "<projekt> [--clean]", "Usuwa projekt z Agentbox i odinstalowuje jego pluginy; --clean najpierw sprząta pliki"),
        CommandSpec("project remove-missing", "[--yes]", "Usuwa z Agentbox projekty, których folderu nie ma"),
        CommandSpec("project root-add", "<nazwa> <folder> \(selectionOptions) [--gitignore on|off] [--folders a,b] [--no-watch]", "Tworzy folder-grupę; wybór kopiuje się do każdego dodanego projektu"),
        CommandSpec("project root-set", "<folder> [--name x] [--watch on|off]", "Zmienia nazwę folderu i obserwowanie nowych podfolderów"),
        CommandSpec("project roots", "Foldery nadrzędne"),
        CommandSpec("project scan", "[--root folder]", "Nowe podfoldery w obserwowanych folderach"),
        CommandSpec("project adopt-new", "[--root folder] [--yes] [--sync]", "Dodaje nowe podfoldery jako projekty"),
        CommandSpec("project ignore-new", "[--root folder]", "Pomija nowe podfoldery w kolejnych skanach"),
        CommandSpec("project unignore", "<folder>", "Czyści listę pominiętych podfolderów"),

        CommandSpec("sync project", "<projekt> [--dry-run] [--overwrite]", "Synchronizuje skille, MCP, dokumenty, pluginy i hooki projektu; --overwrite nadpisuje skille, wpisy MCP i hooki zmienione w projekcie"),
        CommandSpec("sync all", "[--dry-run]", "Synchronizuje wszystkie projekty"),
        CommandSpec("sync global", "[--skills a,b] [--docs id] [--no-doc] [--hooks a,b] [--dry-run]", "Zapisuje wybór Tego Maca i synchronizuje katalogi użytkownika, w tym hooki w ~/.claude/settings.json i ~/.codex/hooks.json"),
        CommandSpec("global adopt-changes", "[--yes]", "Przejmuje do biblioteki skille zmienione w katalogach użytkownika"),

        CommandSpec("mcp list", "[--json]", "Serwery MCP w bibliotece; w JSON nazwy zmiennych, bez wartości"),
        CommandSpec("mcp check", "[--live] [--accept-tools] [--json]", "Sprawdza zmienne, programy, adresy i synchronizację; --live uruchamia serwery, liczy tokeny narzędzi i wykrywa ich zmiany"),
        CommandSpec("mcp env", "<serwer> <klucz> [--var NAZWA]", "Przenosi wskazaną wartość z mcp.json do ~/.config/agentbox/mcp.env; projekty dostają ${NAZWA}"),
        CommandSpec("mcp backups", "[projekt] [--json]", "Kopie plików MCP sprzed zmian Agentboxa (20 na plik)"),
        CommandSpec("mcp restore", "<id>", "Przywraca plik MCP z kopii; bieżąca wersja też trafia do kopii"),
        CommandSpec("mcp server add", "<nazwa> --command CMD [--args a,b] [--env K=ZMIENNA] | --url URL [--headers K=ZMIENNA] [--tags x,y]", "Dodaje serwer MCP"),
        CommandSpec("mcp server remove", "<nazwa...>", "Usuwa serwery i ich przypisania"),
        CommandSpec("mcp server enable", "<nazwa>", "Włącza serwer"),
        CommandSpec("mcp server disable", "<nazwa>", "Wyłącza serwer; zostaje w bibliotece"),
        CommandSpec("mcp server duplicate", "<nazwa> <nowa>", "Niezależna kopia serwera"),
        CommandSpec("mcp server tag", "<nazwa> <tag...>", "Zastępuje tagi serwera"),
        CommandSpec("mcp server edit", "<nazwa> --file plik|- [--name nowa]", "Zastępuje konfigurację serwera JSON-em z mcp export"),
        CommandSpec("mcp import", "<plik|-> [--servers a,b] [--yes]", "Importuje serwery z JSON-a mcpServers"),
        CommandSpec("mcp export", "[<nazwa>]", "JSON serwerów, wartości wprost (także tokeny)"),
        CommandSpec("mcp usage", "<nazwa>", "Gdzie serwer faktycznie trafia"),
        CommandSpec("mcp preview", "<projekt>", "Pliki MCP projektu tak, jak zostaną zapisane"),
        CommandSpec("mcp sync", "<projekt>", "Zapisuje wyłącznie pliki MCP projektu"),

        CommandSpec("docs list", "[--json]", "Dokumenty w bibliotece"),
        CommandSpec("docs show", "<id>", "Treść dokumentu"),
        CommandSpec("docs new", "<id> [--name x] [--tags a,b] [--file plik|-]", "Tworzy dokument"),
        CommandSpec("docs edit", "<id> [--name x] [--file plik|-]", "Zmienia nazwę lub treść dokumentu"),
        CommandSpec("docs tag", "<id> <tag...>", "Zastępuje tagi dokumentu"),
        CommandSpec("docs delete", "<id...>", "Usuwa dokumenty i ich przypisania"),
        CommandSpec("docs usage", "<id>", "Gdzie dokument faktycznie trafia"),
        CommandSpec("docs preview", "<projekt>", "AGENTS.md projektu tak, jak zostanie zapisany"),
        CommandSpec("docs sync", "<projekt>", "Zapisuje wyłącznie dokumenty projektu"),

        CommandSpec("plugin list", "[--json]", "Definicje pluginów i to, gdzie są wybrane"),
        CommandSpec("plugin add", "<nazwa> <plugin@marketplace> [--marketplace źródło] [--scope project|local]", "Dodaje definicję pluginu do biblioteki"),
        CommandSpec("plugin set", "<nazwa> [--name x] [--plugin p@m] [--marketplace źródło] [--scope project|local]", "Zmienia definicję pluginu"),
        CommandSpec("plugin remove", "<nazwa...>", "Usuwa definicje z biblioteki i wyborów, odinstalowując je z projektów"),
        CommandSpec("plugin update", "[nazwa...]", "Aktualizuje zainstalowane pluginy w projektach (claude plugin update)"),

        CommandSpec("hook list", "[--json]", "Hooki w bibliotece: zdarzenie, klienci, komenda i to, gdzie są wybrane"),
        CommandSpec("hook events", "Zdarzenia hooków i klienci, którzy je znają"),
        CommandSpec("hook add", "<nazwa> --event Zdarzenie --command CMD [--matcher wzorzec] [--timeout s] [--tools claude,codex]", "Dodaje hook do biblioteki"),
        CommandSpec("hook set", "<nazwa> [--name x] [--event Zdarzenie] [--command CMD] [--matcher wzorzec] [--timeout s] [--tools claude,codex]", "Zmienia hook; pusta wartość --matcher albo --timeout je czyści"),
        CommandSpec("hook remove", "<nazwa...>", "Usuwa hooki z biblioteki i wyborów; z plików klientów znikają przy synchronizacji"),
        CommandSpec("hook usage", "<nazwa>", "Gdzie hook faktycznie trafia"),
        CommandSpec("hook check", "[--json]", "Czy program każdego hooka istnieje: w PATH, pod podaną ścieżką albo w projektach, które go wybrały"),

        CommandSpec("backup list", "Pełne backupy biblioteki"),
        CommandSpec("backup create", "[--name nazwa]", "Tworzy pełny backup; nazwany nie wypada przez codzienne automatyczne"),
        CommandSpec("backup restore", "<nazwa> [--yes]", "Zastępuje bibliotekę zawartością backupu"),
        CommandSpec("backup delete", "<nazwa>", "Usuwa pełny backup"),
        CommandSpec("snapshot list", "Snapshoty metadanych biblioteki"),
        CommandSpec("snapshot restore", "<nazwa> [--yes]", "Przywraca metadane z snapshotu"),

        CommandSpec("trash list", "[--json]", "Usunięte skille, które można przywrócić"),
        CommandSpec("trash restore", "<skill>", "Przywraca skill z kosza do biblioteki, bez przypisań do projektów"),
        CommandSpec("trash empty", "[--yes]", "Usuwa zawartość kosza na zawsze"),
        CommandSpec("git status", "[--json]", "Stan repozytorium biblioteki"),
        CommandSpec("git init", "[adres]", "Włącza Gita w bibliotece: tylko skills/, catalog.json i docs.json"),
        CommandSpec("git push", "[--message tekst]", "Zapisuje zmiany biblioteki i wypycha je"),
        CommandSpec("git pull", "Pobiera bibliotekę ze zdalnego repozytorium; najpierw snapshot"),
        CommandSpec("library", "Folder biblioteki i skąd się bierze"),
        CommandSpec("library move", "<folder>", "Przełącza na bibliotekę w folderze; pusty folder dostaje kopię obecnej")
    ]

    public static var help: String {
        let top = commands.filter { $0.path.count == 1 && !groups.map(\.name).contains($0.path[0]) }
        let width = (top.map { "agentbox \($0.path[0])" } + groups.map { "agentbox \($0.name) …" }).map(\.count).max() ?? 0
        let line: (String, String) -> String = { "  " + $0.padding(toLength: width + 2, withPad: " ", startingAt: 0) + $1 }
        return (["Agentbox — skille, MCP, dokumenty i pluginy dla Claude, Codex, OpenCode i Vibe", ""]
            + top.map { line("agentbox \($0.path[0])", $0.summary) }
            + [""]
            + groups.map { line("agentbox \($0.name) …", $0.summary) }
            + ["", "  agentbox --version", "", "Składnia polecenia: agentbox <polecenie> --help. Polecenia grupy: agentbox <grupa> --help."]
        ).joined(separator: "\n")
    }

    /// Commands under `prefix`, one per line with what each does.
    static func help(under prefix: [String]) -> String {
        let matching = commands.filter { $0.path.starts(with: prefix) }
        return (["Użycie: agentbox \(prefix.joined(separator: " ")) <polecenie>"]
            + matching.flatMap { ["  \($0.usage)", "      \($0.summary)"] }
            + ["Szczegóły: agentbox \(prefix.joined(separator: " ")) <polecenie> --help"]
        ).joined(separator: "\n")
    }

    static func help(for spec: CommandSpec) -> String { "Użycie: \(spec.usage)\n\(spec.summary)" }

    /// Rejects `--options` the matched command does not declare, instead of letting helpers ignore
    /// removed flags like `--tools` or typos. Unknown commands or subcommands are left to the
    /// command switch so they keep producing group usage.
    static func rejectUnknownOptions(in args: [String]) throws {
        guard !args.isEmpty else { return }
        var words = Array(args.prefix { !$0.hasPrefix("-") })
        if words.first == "plugins" { words[0] = "plugin" }
        if words.first == "hooks" { words[0] = "hook" }
        guard !words.isEmpty else { return }
        let matched = (1...min(words.count, 3)).reversed().compactMap { length -> CommandSpec? in
            let prefix = Array(words.prefix(length))
            return commands.first { $0.path == prefix }
        }.first
        guard let spec = matched else { return }
        let allowed = Set(spec.options)
        let booleanFlags: Set<String> = ["--yes", "--dry-run", "--clean", "--replace", "--no-watch", "--no-doc", "--sync", "--all", "--overwrite", "--help", "--json", "--accept-audit", "--live", "--accept-tools", "--fix"]
        var index = 0
        while index < args.count {
            let arg = args[index]
            if arg.hasPrefix("--") {
                let flag = arg.split(separator: "=", maxSplits: 1).first.map(String.init) ?? arg
                guard allowed.contains(flag) else {
                    throw UsageError("Nieznana opcja \(flag) dla `agentbox \(spec.path.joined(separator: " "))`\n\n\(help(for: spec))")
                }
                if !arg.contains("=") && !booleanFlags.contains(flag) { index += 1 }
            }
            index += 1
        }
    }

    /// `--help` anywhere: the deepest command or group the words name.
    static func help(forWords words: [String]) -> String {
        for length in stride(from: words.count, to: 0, by: -1) {
            let prefix = Array(words.prefix(length))
            if let exact = commands.first(where: { $0.path == prefix }), !commands.contains(where: { $0.path.count > length && $0.path.starts(with: prefix) }) {
                return help(for: exact)
            }
            if commands.contains(where: { $0.path.count > length && $0.path.starts(with: prefix) }) { return help(under: prefix) }
        }
        return help
    }

    static var projectUsage: String { help(under: ["project"]) }
    static var syncUsage: String { help(under: ["sync"]) }
    static var mcpUsage: String { help(under: ["mcp"]) }
    static var docsUsage: String { help(under: ["docs"]) }
    static var pluginUsage: String { help(under: ["plugin"]) }
    static var hookUsage: String { help(under: ["hook"]) }
    static func usage(_ path: String) -> String {
        commands.first { $0.path.joined(separator: " ") == path }.map(help(for:)) ?? help
    }

    /// `agentbox completion zsh`: commands, subcommands and each command's options, from the list
    /// above. Paths fall back to file names.
    static func zshCompletion() -> String {
        func words(_ list: [String]) -> String { list.map { "'\($0)'" }.joined(separator: " ") }
        func unique(_ list: [String]) -> [String] { list.reduce(into: []) { if !$0.contains($1) { $0.append($1) } } }
        let top = unique(commands.map { $0.path[0] }) + ["help", "--version"]
        var nested: [String: [String]] = [:]
        // Every level of a path, so `mcp` offers `server` as well as `list`.
        for spec in commands {
            for depth in spec.path.indices.dropFirst() {
                nested[spec.path.prefix(depth).joined(separator: " "), default: []].append(spec.path[depth])
            }
        }
        let withOptions = commands.filter { !$0.options.isEmpty }.sorted { $0.path.joined(separator: " ").count > $1.path.joined(separator: " ").count }
        var script = [
            "#compdef agentbox",
            "# Wygenerowane przez: agentbox completion zsh",
            "_agentbox() {",
            "  local line=\"${words[2]} ${words[3]} ${words[4]}\"",
            "  if [[ ${words[CURRENT]} == -* ]]; then",
            "    case \"$line\" in"
        ]
        for spec in withOptions {
            let key = spec.path.joined(separator: " ")
            script.append("      \"\(key)\"|\"\(key) \"*) compadd -- \(words(spec.options)); return ;;")
        }
        script += ["    esac", "    return", "  fi", "  if (( CURRENT == 2 )); then compadd -- \(words(top)); return; fi", "  case \"$line\" in"]
        for key in nested.keys.sorted(by: { $0.count > $1.count }) {
            let depth = key.split(separator: " ").count + 2
            script.append("    \"\(key) \"*) if (( CURRENT == \(depth) )); then compadd -- \(words(unique(nested[key]!))); return; fi ;;")
        }
        script += ["  esac", "  _files", "}", "compdef _agentbox agentbox"]
        return script.joined(separator: "\n")
    }
}
