import Foundation

/// The `agentbox` skill: lets an agent manage the library from a conversation through this CLI.
/// Compiled in rather than shipped as a resource, so the standalone `agentbox` binary has it too.
/// `builtin: agentbox` in its front matter marks a copy Agentbox may refresh.
enum BuiltInSkill {
    static let id = "agentbox"
    static let marker = "builtin: agentbox"

    static let markdown = """
    ---
    name: agentbox
    description: >
      Obsługuje bibliotekę Agentbox przez CLI `agentbox`: skille, serwery MCP, dokumenty AGENTS.md
      pluginy Claude i hooki przypisane do projektów, ich synchronizację, kosz, analizę użycia, audyt,
      kontrolę MCP i Gita biblioteki. Użyj, gdy użytkownik chce dodać, przypisać, usunąć albo
      zsynchronizować skill, serwer MCP, dokument, plugin lub hook, sprawdzić stan projektów, zobaczyć,
      których skilli nie używa, przywrócić coś z kosza albo wysłać bibliotekę na inny komputer.
    metadata:
      builtin: agentbox
    ---

    # agentbox — biblioteka skilli i MCP przez CLI

    Agentbox trzyma jedną bibliotekę i zapisuje z niej pliki do projektów. Zmieniaj ją wyłącznie
    poleceniami `agentbox` — CLI sprawdza konflikty, robi snapshot i cofa częściowe zapisy.

    ## Zasady

    1. Nie edytuj ręcznie plików biblioteki ani plików, które Agentbox zapisał w projektach.
    2. Nazwy bierz z list (`agentbox list`, `mcp list`, `docs list`, `plugin list`, `hook list`, `project list`).
       Do przetwarzania wyniku używaj `--json`, gdy polecenie je przyjmuje.
    3. Przed synchronizacją pokaż podgląd (`--dry-run`), potem wykonaj.
    4. Pytaj o zgodę przed: `delete`, `mcp server remove`, `docs delete`, `plugin remove`, `hook remove`,
       `project remove`, `project unsync`, `backup restore`, `snapshot restore`, `trash empty`,
       `library move`, `git pull`, każdym `--overwrite` i `sync global`. Polecenia z `--yes`
       uruchom najpierw bez niego.
    5. `mcp export` i `mcp preview` wypisują tokeny wprost — nie cytuj ich.
    6. Commit i push (`agentbox git push`) tylko na prośbę użytkownika.

    ## Prośba → polecenia

    | Użytkownik chce | Polecenia |
    |---|---|
    | Co ma projekt / stan wszystkich | `agentbox project explain <projekt>`, `agentbox project status` |
    | Dodać skill | `agentbox add <folder\\|git-url>`; nowy: `agentbox new <id> --file -` |
    | Dodać serwer MCP | `agentbox mcp server add <nazwa> --command CMD --args a,b` albo `--url URL`; JSON: `agentbox mcp import - --yes` |
    | Przypisać / odpiąć | `agentbox project set <projekt…> --add-skills a --remove-servers b …`; dokument: `--docs <id>` |
    | Dodać hook | `agentbox hook events`, potem `agentbox hook add <nazwa> --event E --command CMD [--matcher M] [--tools claude,codex]`; przypisz: `agentbox assign hook <nazwa> --add <projekt>` |
    | Zsynchronizować | `agentbox sync project <projekt> --dry-run`, potem bez; wszystko: `agentbox sync all` |
    | Zaktualizować skille z Git | `agentbox update --all --dry-run`, potem `agentbox update --all`; krytyczny audyt: `--accept-audit` tylko na prośbę |
    | Nowe skille w repozytoriach | linie `+ nowy w …` z `update --all --dry-run` — dodaje `agentbox add <repo> --path <folder>` |
    | Usunąć skill | `agentbox delete <skill…>` — trafia do kosza na 7 dni |
    | Przywrócić usunięty skill | `agentbox trash list`, `agentbox trash restore <skill>` |
    | Których skilli nie używam / ile kosztują | `agentbox analyze [projekt] [--days 30]` |
    | Czy skill jest bezpieczny | `agentbox audit [skill…]` |
    | Czy skill jest dobrze napisany | `agentbox lint [skill…]` |
    | Śmieci w konfiguracji Claude Code, Codex, OpenCode | `agentbox doctor`; `--fix` (usuwa też transkrypcje projektów bez folderu) tylko na prośbę |
    | Czy komendy hooków istnieją | `agentbox hook check` |
    | Czy serwery MCP działają / ile kosztują ich narzędzia | `agentbox mcp check`, na żywo: `agentbox mcp check --live` |
    | Token z `mcp.json` do zmiennej | `agentbox mcp env <serwer> <KLUCZ> [--var NAZWA]` — tylko wskazany przez użytkownika |
    | Cofnąć zmianę pliku MCP w projekcie | `agentbox mcp backups [projekt]`, `agentbox mcp restore <id>` |
    | Biblioteka na innym komputerze | `agentbox git status`, `git init <adres>`, `git push`, `git pull` |
    | Backup | `agentbox backup create --name <opis>` |

    ## Błędy

    - Skill zmieniony w projekcie: `agentbox project adopt-changes <projekt>` albo, na prośbę, `sync project <projekt> --overwrite`.
    - Konflikt przy aktualizacji (zmiany w bibliotece i w źródle w tych samych liniach): pokaż pliki; `agentbox update <skill> --overwrite` porzuca zmiany z biblioteki — tylko na prośbę.
    - Wpis MCP o tej samej nazwie w projekcie: identyczny Agentbox przejmuje sam; inny — zapytaj, czy usunąć wpis, czy zmienić nazwę serwera.
    - Nieznana nazwa: polecenie niczego nie zmieniło — sprawdź właściwą w liście.

    Odpowiadaj krótko: co zmieniono, w których projektach, co czeka na decyzję.

    """
}

extension SkillboxService {
    /// Adds the built-in `agentbox` skill to the library or refreshes the copy Agentbox put there.
    /// A skill of that name without the marker is someone's own and stays unless `replace`.
    @discardableResult
    public func installBuiltInSkill(replace: Bool = false) async throws -> (skill: Skill, created: Bool) {
        let markdown = BuiltInSkill.markdown
        if let existing = try await store.catalog().skills.first(where: { $0.id == BuiltInSkill.id }) {
            let file = try await skillDirectory(existing.id).appending(path: "SKILL.md")
            let current = FileManager.default.fileExists(atPath: file.path) ? try Self.existingText(at: file) : ""
            guard replace || current.contains(BuiltInSkill.marker) else {
                throw SkillboxError.invalidInput("skill \(BuiltInSkill.id) już jest w bibliotece i nie jest wbudowaną wersją — dodaj --replace, żeby go zastąpić")
            }
            guard existing.source.kind == .local else { throw SkillboxError.invalidInput("skill \(BuiltInSkill.id) pochodzi z Git — usuń go najpierw") }
            if current != markdown { try await saveSkillMarkdown(skillID: existing.id, content: markdown) }
            return (existing, false)
        }
        let skill = try await createSkill(id: BuiltInSkill.id, name: BuiltInSkill.id, description: "", content: markdown, tags: [])
        try await saveSkillMarkdown(skillID: skill.id, content: markdown)
        return (skill, true)
    }
}
