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

    static let selectionOptions = "[--tools t] [--skills a,b] [--tags x] [--exclude a,b] [--servers a,b] [--server-tags x] [--docs a,b] [--doc-tags x] [--plugins a,b]"

    static let groups: [(name: String, summary: String)] = [
        ("project", "projekty i foldery nadrzędne"),
        ("sync", "synchronizacja projektów i Tego Maca"),
        ("global", "zmiany w skillach Tego Maca"),
        ("mcp", "serwery MCP"),
        ("docs", "dokumenty (AGENTS.md)"),
        ("plugin", "pluginy Claude Code"),
        ("backup", "pełne backupy biblioteki"),
        ("snapshot", "snapshoty metadanych biblioteki"),
        ("library", "folder biblioteki")
    ]

    static let commands: [CommandSpec] = [
        CommandSpec("list", "Skille w bibliotece: identyfikator, tagi, źródło"),
        CommandSpec("add", "<folder|git-url> [--path podfolder] [--branch main] [--id nazwa]", "Dodaje skill z dysku albo wszystkie skille z repozytorium Git"),
        CommandSpec("new", "<id> [--name x] [--description y] [--tags a,b] [--file plik|-]", "Tworzy skill w bibliotece"),
        CommandSpec("edit", "<skill> --file plik|-", "Zastępuje SKILL.md skilla lokalnego"),
        CommandSpec("attach", "<skill> <plik|folder...> [--replace]", "Dodaje pliki i foldery do skilla lokalnego"),
        CommandSpec("files", "<skill>", "Pliki dodatkowe skilla: ścieżka, rozmiar, wykonywalność"),
        CommandSpec("tag", "<skill> <tag...>", "Zastępuje tagi skilla"),
        CommandSpec("tags", "[rename <stary> <nowy>]", "Tagi z liczbą użyć; rename zmienia nazwę wszędzie naraz"),
        CommandSpec("update", "<skill|--all> [--dry-run]", "Aktualizuje skille z Git (z --dry-run tylko pokazuje różnice)"),
        CommandSpec("delete", "<skill...>", "Usuwa skille z biblioteki i ich przypisania"),
        CommandSpec("usage", "<skill>", "Gdzie skill faktycznie trafia"),
        CommandSpec("adopt-library", "[--yes]", "Dodaje do katalogu foldery skilli zapisane wprost w bibliotece"),
        CommandSpec("tools", "[set claude,codex,opencode,vibe]", "Klienci używani na tym Macu"),
        CommandSpec("refresh", "Aktualizacje skilli, pełny backup i synchronizacja wszystkich projektów"),
        CommandSpec("completion", "zsh", "Skrypt podpowiadania komend dla zsh"),

        CommandSpec("project list", "Projekty: nazwa, folder, narzędzia"),
        CommandSpec("project status", "Stan każdego projektu względem biblioteki"),
        CommandSpec("project explain", "<projekt>", "Co Agentbox wybrał dla projektu i dlaczego"),
        CommandSpec("project add", "<nazwa> <folder> [--tools t] [--defaults]", "Dodaje projekt; --defaults startuje z domyślnych ustawień"),
        CommandSpec("project set", "<projekt> [--name x] [--path folder] [--gitignore on|off] \(selectionOptions)", "Zmienia projekt; tylko podane opcje, pusta wartość czyści"),
        CommandSpec("project own", "<projekt>", "Własne ustawienia zamiast ustawień folderu (start: to, co dziedziczył)"),
        CommandSpec("project follow", "<projekt...> [--yes]", "Z powrotem na ustawienia folderu; usuwa własny wybór"),
        CommandSpec("project defaults", selectionOptions, "Domyślne ustawienia nowych projektów (bez opcji: wypisuje)"),
        CommandSpec("project add-tool", "<narzędzie>", "Dodaje klienta do wszystkich folderów i projektów z własnymi ustawieniami"),
        CommandSpec("project adopt", "<projekt> [--yes]", "Kopiuje do biblioteki niezarządzane skille z projektu"),
        CommandSpec("project adopt-changes", "<projekt> [--yes]", "Przejmuje do biblioteki zarządzane skille zmienione w projekcie"),
        CommandSpec("project unsync", "<projekt>", "Usuwa z folderu projektu pliki zapisane przez Agentbox"),
        CommandSpec("project remove", "<projekt> [--clean]", "Usuwa projekt z Agentbox; --clean najpierw sprząta pliki"),
        CommandSpec("project remove-missing", "[--yes]", "Usuwa z Agentbox projekty, których folderu nie ma"),
        CommandSpec("project root-add", "<nazwa> <folder> [--tools t] [--skills a,b] [--tags x] [--folders a,b] [--gitignore] [--no-watch]", "Tworzy folder nadrzędny ze wspólnymi ustawieniami"),
        CommandSpec("project root-adopt", "<nazwa> <folder> [--tools t] [--skills a,b] [--tags x] [--keep-own a,b] [--gitignore] [--no-watch]", "Łączy istniejące projekty z folderu we wspólne ustawienia"),
        CommandSpec("project root-set", "<folder> [--name x] [--gitignore on|off] [--watch on|off] \(selectionOptions)", "Zmienia wspólne ustawienia folderu"),
        CommandSpec("project root-remove", "<folder>", "Usuwa wspólne ustawienia; projekty zachowują to, co dziedziczyły"),
        CommandSpec("project roots", "Foldery nadrzędne"),
        CommandSpec("project scan", "[--root folder]", "Nowe podfoldery w obserwowanych folderach"),
        CommandSpec("project adopt-new", "[--root folder] [--yes] [--sync]", "Dodaje nowe podfoldery jako projekty"),
        CommandSpec("project ignore-new", "[--root folder]", "Pomija nowe podfoldery w kolejnych skanach"),
        CommandSpec("project unignore", "<folder>", "Czyści listę pominiętych podfolderów"),

        CommandSpec("sync project", "<projekt> [--dry-run]", "Synchronizuje skille, MCP, dokumenty i pluginy projektu"),
        CommandSpec("sync all", "[--dry-run]", "Synchronizuje wszystkie projekty"),
        CommandSpec("sync global", "[--skills a,b] [--tags x] [--exclude a,b] [--docs id] [--doc-tags x] [--no-doc] [--tools t] [--dry-run]", "Zapisuje wybór Tego Maca i synchronizuje katalogi użytkownika"),
        CommandSpec("global adopt-changes", "[--yes]", "Przejmuje do biblioteki skille zmienione w katalogach użytkownika"),

        CommandSpec("mcp list", "Serwery MCP w bibliotece"),
        CommandSpec("mcp server add", "<nazwa> --command CMD [--args a,b] [--env K=ZMIENNA] | --url URL [--headers K=ZMIENNA] [--tags x,y]", "Dodaje serwer MCP"),
        CommandSpec("mcp server remove", "<nazwa>", "Usuwa serwer i jego przypisania"),
        CommandSpec("mcp server enable", "<nazwa>", "Włącza serwer"),
        CommandSpec("mcp server disable", "<nazwa>", "Wyłącza serwer; zostaje w bibliotece"),
        CommandSpec("mcp server duplicate", "<nazwa> <nowa>", "Niezależna kopia serwera"),
        CommandSpec("mcp server tag", "<nazwa> <tag...>", "Zastępuje tagi serwera"),
        CommandSpec("mcp server edit", "<nazwa> --file plik|- [--name nowa]", "Zastępuje konfigurację serwera JSON-em z mcp export"),
        CommandSpec("mcp import", "<plik|-> [--servers a,b] [--yes]", "Importuje serwery z JSON-a mcpServers"),
        CommandSpec("mcp export", "[<nazwa>]", "JSON serwerów, wartości wprost (także tokeny)"),
        CommandSpec("mcp usage", "<nazwa>", "Gdzie serwer faktycznie trafia"),
        CommandSpec("mcp assign", "<projekt> --servers a,b [--tags x,y]", "Zastępuje serwery i tagi MCP projektu"),
        CommandSpec("mcp preview", "<projekt>", "Pliki MCP projektu tak, jak zostaną zapisane"),
        CommandSpec("mcp sync", "<projekt>", "Zapisuje wyłącznie pliki MCP projektu"),
        CommandSpec("mcp global list", "<projekt|folder> [--folder]", "Globalne serwery klientów i ich stan w projekcie"),
        CommandSpec("mcp global disable", "<projekt|folder> <narzędzie> <serwer> [--folder]", "Wyłącza globalny serwer w projekcie albo folderze"),
        CommandSpec("mcp global enable", "<projekt|folder> <narzędzie> <serwer> [--folder]", "Włącza z powrotem globalny serwer"),
        CommandSpec("mcp global defaults", "[add|remove <narzędzie> <serwer>]", "Z czym startuje nowy projekt"),

        CommandSpec("docs list", "Dokumenty w bibliotece"),
        CommandSpec("docs new", "<id> [--name x] [--tags a,b] [--file plik|-]", "Tworzy dokument"),
        CommandSpec("docs edit", "<id> [--name x] [--file plik|-]", "Zmienia nazwę lub treść dokumentu"),
        CommandSpec("docs tag", "<id> <tag...>", "Zastępuje tagi dokumentu"),
        CommandSpec("docs delete", "<id>", "Usuwa dokument"),
        CommandSpec("docs usage", "<id>", "Gdzie dokument faktycznie trafia"),
        CommandSpec("docs assign", "<projekt> --docs a,b [--tags x,y]", "Zastępuje dokumenty i tagi projektu"),
        CommandSpec("docs preview", "<projekt>", "AGENTS.md projektu tak, jak zostanie zapisany"),
        CommandSpec("docs sync", "<projekt>", "Zapisuje wyłącznie dokumenty projektu"),

        CommandSpec("plugin list", "Definicje pluginów i to, gdzie są wybrane"),
        CommandSpec("plugin add", "<nazwa> <plugin@marketplace> [--marketplace źródło] [--scope project|local]", "Dodaje definicję pluginu do biblioteki"),
        CommandSpec("plugin set", "<nazwa> [--name x] [--plugin p@m] [--marketplace źródło] [--scope project|local]", "Zmienia definicję pluginu"),
        CommandSpec("plugin remove", "<nazwa>", "Usuwa definicję z biblioteki i wyborów"),
        CommandSpec("plugin assign", "<projekt> --plugins a,b", "Zastępuje wybór pluginów projektu"),
        CommandSpec("plugin installed", "<projekt>", "Pluginy, które Claude Code ma w projekcie"),
        CommandSpec("plugin install", "<projekt> <plugin@marketplace> [--marketplace źródło] [--scope project|local]", "Instaluje plugin bez definicji w bibliotece"),
        CommandSpec("plugin uninstall", "<projekt> <plugin@marketplace>", "Usuwa plugin z projektu"),

        CommandSpec("backup list", "Pełne backupy biblioteki"),
        CommandSpec("backup create", "Tworzy pełny backup"),
        CommandSpec("backup restore", "<nazwa> [--yes]", "Zastępuje bibliotekę zawartością backupu"),
        CommandSpec("backup delete", "<nazwa>", "Usuwa pełny backup"),
        CommandSpec("snapshot list", "Snapshoty metadanych biblioteki"),
        CommandSpec("snapshot restore", "<nazwa> [--yes]", "Przywraca metadane z snapshotu"),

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
