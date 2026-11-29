# Plan uproszczenia Agentbox

Dokument dla dewelopera. Opisuje, co usunąć z aplikacji, dlaczego, co użytkownik traci, jak przenieść jego dane i co dokładnie zmienić w kodzie, testach i dokumentacji. Stan na wersję 0.45.1 (2026-11-29).

## Cel

Agentbox ma dziś kilka sposobów przypisania tej samej rzeczy do projektu (wprost, tagiem, przez folder nadrzędny, z wykluczeniem), osobne narzędzia na projekt i funkcje, z których nikt nie korzysta. Każda z nich mnoży stany, które widok, CLI, synchronizacja i wyjaśnienia (`project explain`) muszą obsłużyć osobno.

Model docelowy ma trzy pojęcia:

- **Biblioteka** — skille, serwery MCP, dokumenty, pluginy. Tagi służą do porządkowania i filtrowania.
- **Projekt** — folder i lista wybranych rzeczy: te skille, te serwery, ten dokument, te pluginy.
- **Ten Mac** — to samo dla katalogów użytkownika.

Do tego jedno ustawienie globalne: używane narzędzia.

## Zasady, których plan nie łamie

1. **Po aktualizacji nic nie zmienia się w plikach projektów.** Migracja zamienia stare ustawienia na równoważne nowe; pierwszy podgląd synchronizacji po aktualizacji ma pokazać `bez zmian` w każdym projekcie. Wyjątek wymagający decyzji: narzędzia (etap 3).
2. **Zgodność w dół.** Wersja 0.45.x otwierająca bibliotekę po migracji musi widzieć ten sam wybór, inaczej jej synchronizacja usunie pliki. Migracja zapisuje więc dane w postaci, którą stara wersja odczyta poprawnie (szczegóły przy każdym etapie).
3. **Zabezpieczenia zostają:** podgląd przed zapisem, transakcje z cofaniem, manifesty i ochrona ręcznie dodanych plików, snapshoty i pełne backupy. One sprawiają, że aplikacja jest bezpieczna, nie skomplikowana.
4. **Okno i CLI zmieniają się razem** (reguła z `AGENTS.md`). Usunięta funkcja znika z obu, z listy `AgentboxCommand.commands` i z dokumentacji w tym samym wydaniu.
5. **Każdy etap to osobne wydanie** z migracją, testem migracji i przejściem przez skill `agentbox-release`.

## Na czym opiera się plan

Odczyt biblioteki użytkownika (`selections.json`, `projects.local.json`, `mcp.json`, `catalog.json`, `docs.json`) z 2026-11-29:

| Funkcja | Użycie |
|---|---|
| Foldery nadrzędne | 1 folder, 13 projektów w nim, z czego 9 ma własne ustawienia — dziedziczą 4 |
| Wykluczenia skilli (`excludedSkillIDs`) | 0 miejsc |
| Tagi dokumentów (`docTags`) | 0 miejsc |
| Tagi skilli w wyborze (`skillTags`) | 3 miejsca (wybór wprost: 16) |
| Tagi serwerów w wyborze (`serverTags`) | 3 miejsca (wybór wprost: 34) |
| Narzędzia na projekt | 25 miejsc ma wszystkie 4 klienty, 13 — wszystkie bez Vibe |
| Wyłączenia globalnych serwerów MCP | 0 miejsc, brak domyślnych |
| Domyślne dla nowych projektów | ustawione tylko narzędzia |
| Pluginy Claude | 24 miejsca, 5 definicji — **używane** |
| Dokumenty | 12 dokumentów, 12 miejsc — **używane** |
| `selections.json` | 38 wpisów, z czego 16 to wybory projektów, których już nie ma |

Te liczby trzeba odświeżyć przed rozpoczęciem każdego etapu (skrypt w [Dodatek A](#dodatek-a-skrypt-do-odczytu-użycia)).

---

## Etap 1 — usunięcie dziedziczenia z folderu nadrzędnego

### Co znika

- Przełącznik `Ustawienia: Z folderu / Własne` w inspektorze projektu i potwierdzenie powrotu do folderu.
- Ustawienia folderu: `Ustawienia folderu…`, `Wspólne ustawienia…` (łączenie istniejących projektów we wspólne ustawienia), `Usuń wspólne ustawienia folderu…`.
- Akcja `Ustawienia folderu` przy zaznaczeniu wielu projektów.
- Kolumna `Wyjątki`, plakietka `Własne ustawienia` i strzałka „dziedziczy z folderu”.
- Pola `Zapisz ustawienia na folderze nadrzędnym` przy `Dodaj wiele`.
- Promowanie projektu do własnych ustawień przy klikaniu globalnego serwera w `Serwery klientów` (i tak znika w etapie 4).
- CLI: `project own`, `project follow`, `project root-set` (część wyboru), `project root-remove`, `project root-adopt`, `--folder` w `mcp global`.

### Co zostaje

Folder nadrzędny jako: grupa na liście projektów, sposób dodania wielu projektów naraz i obserwowanie nowych podfolderów (`watchesNewFolders`, `ignoredPaths`, baner, `project scan/adopt-new/ignore-new/unignore`). Nowy podfolder dodany z obserwowanego folderu dostaje pusty wybór (albo — opcjonalnie — kopię wyboru wskazanego projektu).

Wspólną zmianę dla wielu projektów robi się przez **edycję zbiorczą**: zaznaczenie kilku projektów → jeden formularz wyboru → zapis do każdego. Ta funkcja jest nowa i musi powstać w tym etapie (w oknie i jako `project set` przyjmujące kilka nazw).

### Dlaczego

Dziedziczenie to najdroższa część kodu: każda operacja na wyborze musi pytać „czyj to wybór — projektu czy folderu?” (`inheritsRoot`, `selectionID(for:)`), a widok i CLI muszą umieć odmówić zmiany projektu dziedziczącego. Korzystają z niego 4 projekty.

### Co traci użytkownik

Zmiana w folderze nie przechodzi już sama na projekty. Zastępuje to edycja zbiorcza zaznaczonych projektów.

### Migracja danych

Dla każdego projektu z `rootID != nil` i `overridesRoot != true`:

1. skopiuj `selections[rootID]` do `selections[projectID]`,
2. skopiuj `mcp.projectDisabledGlobalServers[rootID]` do klucza projektu (w praktyce puste — patrz etap 4),
3. skopiuj `root.manageGitignore` do `project.manageGitignore`,
4. ustaw `overridesRoot = true`.

Punkt 4 zapewnia zgodność w dół: wersja 0.45.x zobaczy projekt z własnymi ustawieniami i użyje jego wyboru. `rootID` zostaje (grupowanie i obserwowanie). Wybór folderu (`selections[rootID]`) zostaje nietknięty — nowa wersja go nie czyta, stara nie ma już projektów, które by go używały.

To dokładnie to, co dziś robi `SkillboxService.useOwnSettings(projectID:)` — migracja może ją wywołać dla każdego dziedziczącego projektu w jednym zapisie (pętla po `config` zamiast osobnych `save`).

Gdzie: jednorazowa migracja przy odczycie konfiguracji, w stylu istniejącej migracji w `SkillboxStore.configuration()` (`Store.swift`, komentarz „Reading them back is the whole migration”), z zapisem i snapshotem przy pierwszym zapisie. Test w `RecoveryMigrationTests`.

### Zmiany w kodzie

**Rdzeń (`Sources/SkillboxCore`)**

- `ProjectRoots.swift`: usunąć `inheritsRoot`, `selectionID(for:)` (zastąpić wszędzie `project.id`), `updateProjectRoot` (zostaje tylko zmiana nazwy, `watchesNewFolders`, `ignoredPaths` — bez `selection`), `deleteProjectRoot` (zostaje jako „przestań grupować i obserwować”: zdejmuje `rootID`), `adoptProjectsIntoRoot`; w `resolved(_:)` usunąć gałąź folderu.
- `Service.swift`: usunąć `useOwnSettings`, `followRoot`, `assertOwnSettings`; w `updateProject` usunąć gałąź „projekt dziedziczący nie ma własnego wyboru”.
- `AttachmentSelection.swift` (`setSelection`), `MCPService.swift` (`setMCPServers`, `setDisabledGlobalServers(projectID:)`), `DocsService.swift` (`setDocs`), `ClaudePlugins.swift` (`setClaudePluginSelection`): usunąć odmowy dla projektów dziedziczących.
- `ProjectConfiguration.swift`: usunąć wyjaśnienia „z folderu nadrzędnego”.
- `Usage.swift`: usunąć liczenie „przez folder nadrzędny”.
- `Models.swift`: `Project.overridesRoot` zostaje w modelu (zgodność w dół), ale nowa wersja zawsze zapisuje `true` dla projektów w folderze. `ProjectRoot` traci pola wyboru (`tools`, `skillIDs`, `tags`, `excludedSkillIDs`, `manageGitignore`) — były i tak wypełniane z `selections`, nie zapisywane.
- `CommandLine+Projects.swift`, `CommandLine+MCP.swift`, `CommandLine+Help.swift`: usunąć wymienione polecenia i opcję `--folder`; `project set` przyjmuje wiele projektów.

**Okno (`Sources/SkillboxApp`)**

- Usunąć: `Projects/GroupRootSetupView.swift`, `Projects/ProjectRootEditor.swift` (zastąpić prostym arkuszem: nazwa, obserwowanie, pominięte), `Projects/ProjectExceptionsCell.swift`.
- `App/AppModel.swift`: usunąć `inheritsRoot`, `root(for:)` w roli dziedziczenia, `followers(of:)`, `promoteToOwnSettings`, `followRoot`, `hasOwnSettingsInRoot`, `adoptGroupIntoRoot`, gałąź folderu w `saveAttachments`, `setGlobalServerDisabled(row:…)`.
- `Projects/Inspector/ProjectInspector.swift` (`sourcePicker`), `ProjectAttachmentsSection.swift` (komunikat „zmiana obejmie N projektów”), `ProjectsView.swift`, `ProjectRowMenu.swift`, `ProjectRowAction.swift`, `ProjectTableRow.swift`, `BatchProjectView.swift`, `BatchProjectRequest.swift`, `ProjectEditor.swift` (`usesOwnSettings`), `Inspector/GroupInspector.swift`.
- Nowe: edycja zbiorcza w pasku zaznaczenia wielu projektów.

### Testy

- Usunąć lub przepisać testy dziedziczenia: `ProjectTests`, `ProjectConfigurationTests`, `DiffAndUsageTests`, `AttachmentSelectionTests`, `ClaudePluginTests`, `CommandLineTests` (`testCommandLineTargetsFolderForGlobalServers…`), `CommandLineParityTests` (`testProjectSwitchesBetweenFolderAndOwnSettings`, `testFolderSettingsAndProjectDefaults`), `AppModelTests`.
- Nowe: test migracji (projekt dziedziczący dostaje kopię wyboru folderu, `overridesRoot == true`, podgląd synchronizacji = bez zmian), test zgodności w dół (bibliotekę po migracji czyta ten sam kod rozstrzygania co w 0.45 — `resolved(_:)` sprzed zmiany wzięty z historii jako fixture), test edycji zbiorczej (okno i CLI).

### Dokumentacja

`USER_GUIDE.md`: sekcje „Ustawienia folderu nadrzędnego”, „Dodawanie wielu projektów”, akapity o przełączniku `Z folderu / Własne`, kolumnie `Wyjątki` i `Serwery klientów` (folder). `CLI.md`: usunięte polecenia. `CHANGELOG.md`: „Usunięto” + opis migracji.

### Kryterium ukończenia

Po aktualizacji biblioteki użytkownika `agentbox sync all --dry-run` pokazuje `+0 ~0 -0` dla każdego projektu; `grep -rn "inheritsRoot\|overridesRoot ==\|selectionID(for" Sources` nie zwraca nic poza migracją.

---

## Etap 2 — jeden sposób przypisywania: wybór wprost

### Co znika

- Przypisywanie skilli i serwerów **tagiem** w wyborze projektu (`skillTags`, `serverTags`).
- **Wykluczenia** skilli (`excludedSkillIDs`) i całe „odznacz skill wciągnięty tagiem”.
- **Tagi dokumentów** w wyborze (`docTags`) i konflikt „więcej niż jeden dokument pasuje”.
- CLI: `--tags`, `--exclude`, `--server-tags`, `--doc-tags` w `project set`, `mcp assign`, `docs assign`, `sync global`, `project root-add`.

### Co zostaje

Tagi na skillach, serwerach i dokumentach — do filtrowania listy, wyszukiwania i zbiorczego zaznaczania. W formularzu wyboru przycisk **„Zaznacz wszystkie z tagiem”** zaznacza je jednorazowo (bez zapamiętywania tagu). `Tagi…` (lista i zmiana nazwy) zostaje, ale bez liczenia „miejsc”.

### Dlaczego

Tag w wyborze to druga, ukryta lista: projekt dostaje skille, których nie widać jako zaznaczonych, a wykluczenia istnieją tylko po to, żeby od tej ukrytej listy odejmować. Z tego bierze się przycinanie (`pruneRedundant`, `prunedServerIDs`, `prunedDocIDs`, `pruned(_:…)`), konflikty dokumentów i połowa wyjaśnień w `project explain`. Użycie: 3 + 3 miejsca z tagami, 0 wykluczeń, 0 tagów dokumentów.

### Co traci użytkownik

Nowy skill z tagiem nie trafia sam do projektów, które wybierały ten tag — trzeba go dodać (zbiorczo: zaznacz projekty → dodaj skill).

### Migracja danych

Dla każdego wpisu w `selections` (projekty, foldery, `global`, `projectDefaults`):

1. `skillIDs = (skillIDs ∪ skille z dowolnym tagiem z skillTags) − excludedSkillIDs` (rozstrzygane tak samo jak dziś w `selectedSkills(ids:tags:excluding:)`),
2. `serverIDs = serverIDs ∪ serwery z tagiem z serverTags`,
3. `docIDs = docIDs ∪ dokument pasujący do docTags` (jeśli pasuje więcej niż jeden, migracja się zatrzymuje z komunikatem — to i tak jest dziś konflikt blokujący synchronizację),
4. wyczyść `skillTags`, `serverTags`, `docTags`, `excludedSkillIDs`.

Zgodność w dół: stara wersja czyta te same pola; puste tagi i pełna lista wprost dają w niej ten sam wynik. Pola zostają w modelu (`AttachmentSelection`), nowa wersja zapisuje je puste.

### Zmiany w kodzie

**Rdzeń**

- `AttachmentSelection.swift`: usunąć `pruned`, `prunedDocIDs`; `setSelection` zapisuje wybór bez przycinania.
- `Service.swift`: `pruneRedundant`, `normalizedTags` w roli wyboru, `selectedSkills(ids:tags:excluding:)` → `selectedSkills(ids:)`; `configureProject` (tylko w testach) do usunięcia.
- `MCPService.swift`: `prunedServerIDs`, dobór serwerów po tagu przy renderowaniu.
- `DocsService.swift`: dobór dokumentu po tagu, konflikt dokumentów.
- `GlobalSync.swift`: wybór skilli i dokumentu Tego Maca bez tagów.
- `ProjectConfiguration.swift`, `Usage.swift`: bez gałęzi „przez tag” i „wykluczony”.
- `Tags.swift`: `renameTag` przestaje przepisywać wybory miejsc; `tagSummaries` bez kolumny „miejsca”.
- `CommandLine+*.swift`: usunąć opcje; `applySelectionOptions` traci połowę gałęzi.

**Okno**

- `Shared/AttachmentPicker.swift`, `Shared/SkillPick.swift`, `Shared/SkillCheckGrid.swift`, `Shared/TagCheckGrid.swift`: formularz wyboru = listy z checkboxami + „Zaznacz wszystkie z tagiem”; bez sekcji tagów i wykluczeń.
- `Library/TagManagerView.swift`: bez liczby miejsc.
- `Projects/Inspector/ProjectOverviewSection.swift`: bez źródła „tag”.

### Testy

Przepisać: `AttachmentSelectionTests`, `ProjectConfigurationTests`, `DocsTests` (konflikt dokumentów), `GlobalSyncTests`, `MCPTests` (dobór po tagu), `ReviewRegressionTests` w części tagów, `CommandLineTests`, `CommandLineParityTests` (`--tags`, `--exclude`). Nowe: test migracji (tag + wykluczenie → lista wprost, ten sam wynik synchronizacji; dwa dokumenty po tagu → migracja odmawia).

### Dokumentacja

`USER_GUIDE.md`: „Wykluczenia w projekcie”, „Wybór MCP w projekcie”, „Wybór dokumentu w projekcie” (konflikt), opisy tagów dynamicznych. `CLI.md`: opcje i tabela opcji wyboru.

### Kryterium ukończenia

Podgląd synchronizacji po migracji = bez zmian; `grep -rn "skillTags\|serverTags\|docTags\|excludedSkillIDs" Sources` zwraca tylko model i migrację.

---

## Etap 3 — narzędzia tylko globalnie

### Co znika

- Wybór narzędzi w formularzu projektu, folderu, Tego Maca i domyślnych.
- `project add-tool`, `--tools` w poleceniach projektów i `sync global`.
- **`Domyślne dla nowych projektów`** — po etapach 1–3 zostają w nich tylko narzędzia, a te są globalne. Usunąć `ProjectDefaultsEditor`, `ProjectStart`, `ProjectStartPicker`, `projectDefaults()`/`setProjectDefaults`, `project defaults`, `project add --defaults`.

### Co zostaje

`Ustawienia → Używane narzędzia` (`enabledTools`) decyduje o wszystkich projektach i o Tym Macu.

### Dlaczego

Wszystkie miejsca mają te same klienty (z wyjątkiem Vibe, patrz niżej), a wybór narzędzi jest w każdym formularzu i każdej ścieżce synchronizacji (`resolved.tools`, `activeTools`, `abandonedGlobalTools`, sprzątanie odznaczonego klienta).

### Decyzja do podjęcia przed etapem

13 miejsc nie ma Vibe. Narzędzia globalne z włączonym Vibe **dopiszą tym projektom pliki `.vibe/`** — to jedyna zmiana w plikach projektów w całym planie. Opcje:

- **A (zalecana):** zostawić Vibe włączony globalnie i przyjąć `.vibe/` we wszystkich projektach (pliki są wykluczone w `.git/info/exclude`); podgląd po aktualizacji pokaże to jawnie.
- **B:** wyłączyć Vibe globalnie i przyjąć, że znika z 25 miejsc, które go mają.

### Migracja danych

`enabledTools` zostaje bez zmian. Pole `tools` w każdym wyborze zostaje w modelu; nowa wersja zapisuje w nim pełną listę `enabledTools` (zgodność w dół: stara wersja dalej widzi narzędzia projektu i nie sprząta plików klientów).

### Zmiany w kodzie

`AttachmentSelection.swift` (`addToolEverywhere`), `ProjectRoots.swift`/`Service.swift` (`resolved.tools = activeTools`), `GlobalSync.swift`, `ProjectSync.swift` (sprzątanie klienta odznaczonego w projekcie → sprzątanie klienta wyłączonego globalnie zostaje jak dziś: pomijany, nie sprzątany), `CommandLine+Projects.swift`, `CommandLine+Sync.swift`; okno: `Shared/AttachmentPicker.swift`, `Projects/ProjectFilter.swift`, `Settings/SettingsView.swift`.

### Testy

`EnabledToolsTests`, `GlobalSyncTests`, `AttachmentSelectionTests`, testy `--tools`. Nowe: test, że projekt po migracji ma te same pliki klientów co przed (wariant A: plus `.vibe/` tam, gdzie go nie było).

---

## Etap 4 — usunięcie wyłączania globalnych serwerów MCP

### Co znika

- Arkusz `Serwery klientów…` (`Projects/ClientServersView.swift`, `Projects/GlobalServerRow.swift`), `Wyłącz wszędzie` / `Włącz wszędzie`, `Wyłączaj w nowych projektach i folderach`.
- Zapis wyłączeń do projektów: `enabled = false` w `.codex/config.toml`, `disabledMcpServers` w `.claude/settings.local.json` i ich wpisy w `.git/info/exclude`.
- Rdzeń: `GlobalMCPDiscovery.swift`, `globalMCPServers`, `disabledGlobalServers`, `setDisabledGlobalServers`, `defaultDisabledGlobalServers`, `setDefaultDisabledGlobalServers`, `applyDefaultDisabledGlobalServers`; pola `MCPConfiguration.projectDisabledGlobalServers` i `defaultDisabledGlobalServers` (zostają w dekodowaniu, nowa wersja zapisuje `nil`).
- CLI: cała gałąź `mcp global`.

### Dlaczego

0 użyć. To najbardziej „ekspercka” funkcja: czyta pliki konfiguracyjne klientów, których Agentbox nie zarządza, i dopisuje do projektów nadpisania w dwóch różnych formatach. Serwer globalny wyłącza się w samym kliencie.

### Migracja danych i sprzątanie

Przed usunięciem kodu sprawdzić, czy jakikolwiek projekt ma jeszcze zapisane wyłączenie: manifesty `.skillbox/mcp-manifest.json` z wpisami wyłączeń globalnych albo `disabledMcpServers` zapisane przez Agentbox. Jeśli tak — wydanie pośrednie: kod renderowania zostaje jeszcze w jednej wersji wyłącznie po to, żeby kolejna synchronizacja usunęła te wpisy (wybór już pusty), a dopiero następne wydanie usuwa kod. Jeśli nie (stan na dziś: 0 miejsc) — usuwamy od razu.

### Testy

Usunąć `GlobalMCPTests` i odpowiednie przypadki w `MCPTests`, `ProjectTests`, `CommandLineTests` (`testCommandLineManagesGlobalServerDefaults`, `testCommandLineTargetsFolderForGlobalServers…`). Golden fixtures MCP dla Claude, Codex i OpenCode zaktualizować, jeśli zawierały wyłączenia.

---

## Etap 5 — mniejsze uproszczenia

Każde można wydać osobno, w dowolnej kolejności po etapach 1–4.

| Co | Zmiana | Pliki | Uwagi |
|---|---|---|---|
| Kopie zapasowe | Jedna lista „Przywróć stan z…” łącząca snapshoty i pełne backupy; automatyzacja jako jedno pole wyboru | `Settings/BackupView.swift`, `AppModel` (`loadRecovery`, `loadFullBackups`) | **Tylko widok.** Oba mechanizmy w rdzeniu zostają — `AGENTS.md`: to cała historia odzyskiwania. CLI `backup`/`snapshot` bez zmian. |
| Lista skilli | Tylko grupowanie po repozytorium, bez menu `Grupuj i sortuj` | `Library/Skills/SkillGrouping.swift`, `SkillSort.swift`, `SkillsPane.swift` | Wyszukiwanie i filtr tagu zostają. |
| Edytor całej konfiguracji MCP | Usunąć `Edytuj całą konfigurację` | `Library/MCP/MCPBulkJSONView.swift`, przycisk w `MCPPane.swift`, `AppModel.importMCPJSONAll` i `AppModel.exportMCPConfigurationJSON` (jedyni wywołujący). **`updateMCPServerJSON` zostaje** — używa go edytor JSON pojedynczego serwera | Import JSON i edycja JSON pojedynczego serwera zostają. `agentbox mcp export` zostaje. |
| Ręczne pluginy | Usunąć ręczną instalację i usuwanie pluginów w inspektorze | `Inspector/ClaudeInstalledPluginsSection.swift`, `Inspector/ClaudePluginInstallView.swift`, `ClaudePlugins.swift` (`installClaudePlugin`, `uninstallClaudePlugin`, `claudePlugins(projectPath:)`), `plugin installed/install/uninstall` | Definicje w bibliotece i instalacja przy synchronizacji zostają (24 miejsca). Ręcznie robi się to w Claude Code (`/plugin`). Do decyzji: lista zainstalowanych w `Przeglądzie` bywa przydatna diagnostycznie. |

---

## Sprzątanie danych (można od razu, niezależnie od etapów)

`selections.json` ma 16 wpisów dla projektów, których nie ma w `projects.local.json`. Obecny kod usuwa wybór razem z projektem we wszystkich ścieżkach (`deleteProjects`, `deleteMissingProjects`, `followRoot`, `deleteProjectRoot`), więc pozostałości pochodzą najpewniej ze starszej wersji — nie ustalono z której.

Zrobić: przy odczycie konfiguracji (`SkillboxStore.configuration()`) albo jako jednorazowa migracja — usuwać klucze `selections`, które nie są `global`, id projektu ani id folderu. Z testem w `RecoveryMigrationTests` i snapshotem przed zapisem. Osierocone wpisy są dziś nieszkodliwe (nikt ich nie czyta), ale zawyżają liczby w `Tagi…` i utrudniają takie analizy jak ta.

---

## Kolejność i wydania

| Wydanie | Zawartość | Typ |
|---|---|---|
| 0.46.0 | Sprzątanie osieroconych wyborów + etap 4 (wyłączenia globalnych MCP) | najmniejsze ryzyko, 0 użyć |
| 0.47.0 | Etap 1 (dziedziczenie) + edycja zbiorcza | największy zysk |
| 0.48.0 | Etap 2 (wybór wprost) | |
| 0.49.0 | Etap 3 (narzędzia globalnie, bez domyślnych) — po decyzji o Vibe | jedyna zmiana w plikach projektów |
| 0.50.0+ | Etap 5, po jednej pozycji | |

Lista kontrolna dla każdego wydania:

- [ ] Odświeżony odczyt użycia (Dodatek A) potwierdza założenia etapu.
- [ ] Migracja z testem: dane przed → po, ten sam wynik `previewAllProjectsSync` (poza świadomymi wyjątkami).
- [ ] Test zgodności w dół: bibliotekę po migracji rozstrzyga poprawnie logika z poprzedniej wersji.
- [ ] Na kopii prawdziwej biblioteki (`backup create`, potem `SKILLBOX_HOME=<kopia>`): `agentbox sync all --dry-run` = bez zmian. Nie synchronizować z kopii `Ten Mac` (od 0.45.1 i tak zablokowane).
- [ ] Usunięte polecenia zniknęły z `AgentboxCommand.commands`; `testEveryCommandHasHelpAndCompletion` przechodzi.
- [ ] Zmienione widoki obejrzane na żywo (`SKILLBOX_HOME=<folder> .build/release/AgentboxApp`), łącznie z przejściami.
- [ ] `README.md` (jeśli dotyczy), `USER_GUIDE.md`, `CLI.md`, `CHANGELOG.md` (sekcje „Usunięto” i opis migracji), `AGENTS.md` (reguły, które przestały mieć sens, np. o `--folder`).
- [ ] Pełny release przez skill `agentbox-release`.

## Czego nie ruszamy

- Podglądu przed synchronizacją, transakcji, cofania, manifestów, ochrony ręcznych plików, ochrony `AGENTS.md`/`CLAUDE.md`, `.git/info/exclude` i odmowy zapisu sekretu do śledzonego pliku.
- Snapshotów i pełnych backupów jako mechanizmów (najwyżej ich widok).
- Pluginów Claude (definicje, wybór, instalacja przy synchronizacji) i dokumentów.
- Obserwowania nowych podfolderów i przejmowania skilli z projektów oraz z Tego Maca.
- Nazw legacy (`Skillbox` w modułach, `.skillbox/`, folder `Skillbox`) — wymaga ich zgodność danych.

## Dodatek A: skrypt do odczytu użycia

Tylko odczyt, bez wartości MCP. Uruchamiać w folderze biblioteki (`agentbox library` podaje ścieżkę):

```bash
python3 - <<'EOF'
import json, collections
sel = json.load(open('selections.json'))['selections']
loc = json.load(open('projects.local.json'))
mcp = json.load(open('mcp.json'))
projects = loc.get('projects', []); roots = loc.get('projectRoots') or []
in_root = [p for p in projects if p.get('rootID')]
print('projekty:', len(projects), '| w folderze:', len(in_root),
      '| dziedziczące:', sum(1 for p in in_root if not p.get('overridesRoot')))
used = collections.Counter(f for s in sel.values() for f in
    ['skillIDs','skillTags','excludedSkillIDs','serverIDs','serverTags','docIDs','docTags','claudePluginIDs'] if s.get(f))
print(dict(used))
print('narzędzia:', collections.Counter(tuple(sorted(s.get('tools', []))) for s in sel.values()))
print('wyłączenia globalnych MCP:', len(mcp.get('projectDisabledGlobalServers') or {}))
ids = {p['id'] for p in projects} | {r['id'] for r in roots} | {'global'}
print('osierocone wybory:', len(set(sel) - ids))
EOF
```
