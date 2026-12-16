# Changelog

Wszystkie istotne zmiany w Agentbox są dokumentowane w tym pliku.

Format jest oparty na [Keep a Changelog](https://keepachangelog.com/pl/1.1.0/). Projekt używa wersjonowania semantycznego od pierwszego stabilnego wydania.

## [Unreleased]

## [0.62.0] - 2026-12-16

### Dodano

- `Sprawdź komendy` w `Biblioteka → Hooki` i `agentbox hook check [--json]` sprawdzają, czy program każdego hooka istnieje: w `PATH`, pod podaną ścieżką albo w projektach, które wybrały hook (`$CLAUDE_PROJECT_DIR`). Sprawdzenie niczego nie uruchamia.

### Zmieniono

- Zakładka Hooki nie pokazuje przycisku `Tagi…`, bo hooki nie mają tagów.

## [0.61.0] - 2026-12-16

### Dodano

- Eksport i import biblioteki przenoszą hooki (`Ustawienia → Backup i odzyskiwanie → Eksport i import`, `agentbox export|import --hooks`). Zastąpiony hook zachowuje przypisania w projektach. Pliki eksportu zapisane przez starsze wersje dalej się otwierają.

## [0.60.0] - 2026-12-16

### Dodano

- Hooki Claude Code i Codex w bibliotece (`Biblioteka → Hooki`, `agentbox hook list|events|add|set|remove|usage`). Hook ma zdarzenie, opcjonalny matcher, komendę, limit czasu i klientów. Przypisujesz go do projektów i do Tego Maca jak skill (`agentbox assign hook`, `project set --hooks`, `sync global --hooks`).
- Synchronizacja zapisuje hooki projektu do `.claude/settings.local.json` i `.codex/hooks.json`, a Tego Maca do `~/.claude/settings.json` i `~/.codex/hooks.json`. Agentbox zmienia tylko wpisy, które sam zapisał. Pozostałe ustawienia i hooki zostają bez zmian. Hook zmieniony w projekcie zatrzymuje synchronizację do czasu `--overwrite`. Poprzednia wersja każdego zmienionego pliku trafia do `backups/mcp/`.

## [0.59.1] - 2026-12-16

### Naprawiono

- Sprawdzanie aktualizacji skilli z repozytorium z gałęzią (np. `main`) mogło pominąć nową wersję, gdy repozytorium miało też gałąź o podobnej nazwie (np. `changeset-release/main`). Agentbox pyta teraz o dokładnie tę gałąź.

## [0.59.0] - 2026-12-15

### Dodano

- Edycję przypisań skilli, serwerów MCP, dokumentów i pluginów z biblioteki oraz polecenie `agentbox assign`. W tabeli skilli widać osobno przypisania globalne i projektowe.
- Podsumowanie zasięgu zmian w szczegółach elementu i podczas wyboru projektów.
- Przenoszenie zapisanych wartości MCP do `~/.config/agentbox/mcp.env` z okna oraz sprawdzanie obecności zmiennej w powłoce logowania.

### Zmieniono

- Formularz MCP ukrywa zapisane wartości lokalne do czasu ich odsłonięcia. Przy ustawionym `SKILLBOX_HOME` okno i `agentbox mcp env` chronią rzeczywisty plik zmiennych przed zapisem.

## [0.58.0] - 2026-12-15

### Dodano

- **`agentbox doctor`**: raport pozostałości w konfiguracji Claude Code, Codexa i OpenCode — projekty bez folderu w `~/.claude.json` i `~/.codex/config.toml`, pluginy zainstalowane dla nieistniejących folderów, nieużywane marketplace'y, dane usuniętych pluginów i stare kopie plików (`*.bak`, `*.ccr-*`). Raport niczego nie zmienia; `--json` dla skryptów. `agentbox doctor --fix` usuwa przez samo Claude Code projekty bez folderu (`claude purge`, razem z transkrypcjami) i nieużywane marketplace'y; resztę zostawia do decyzji użytkownika.

## [0.57.0] - 2026-12-15

### Zmieniono

- **Odinstalowanie pluginów Claude**: Agentbox tylko instalował pluginy, więc po usunięciu projektu, odznaczeniu pluginu albo usunięciu definicji w `~/.claude/plugins/installed_plugins.json` zostawał wpis projektu, którego po zniknięciu folderu nie dało się już usunąć. Teraz usunięcie projektu (`project remove`, także `--clean`, i w aplikacji) oraz definicji (`plugin remove`) najpierw odinstalowuje wybrane pluginy przez `claude plugin uninstall`, a plugin odznaczony w projekcie odinstalowuje najbliższa synchronizacja. Pluginy zainstalowane ręcznie zostają. Błąd odinstalowania jest zgłaszany, ale nie blokuje usunięcia.

## [0.56.0] - 2026-12-15

### Zmieniono

- **Nowy klucz podpisu aktualizacji Sparkle**: poprzedni klucz prywatny przepadł. Wersje do 0.55.0 nie przyjmą 0.56.0 przez automatyczną aktualizację (zgłoszą błędny podpis) — zainstaluj ją raz ręcznie z DMG; kolejne aktualizacje działają już normalnie.

### Dodano

- **Aktualizacja pluginów Claude**: synchronizacja tylko instalowała brakujące pluginy, więc raz zainstalowany zostawał w starej wersji. `Biblioteka → Pluginy → Aktualizuj zainstalowane` (dla jednego: `Aktualizuj w projektach`) i `agentbox plugin update [nazwa…]` odświeżają marketplace i uruchamiają `claude plugin update` w każdym projekcie, który ma plugin zainstalowany. `agentbox refresh` i `Odśwież bibliotekę i zsynchronizuj projekty` robią to na końcu, jako krok 4/4.

## [0.55.0] - 2026-12-08

### Dodano

- **Tabela skilli**: lista w `Biblioteka → Skille` ma kolumny `Projekty`, `Użycie 30 dni`, `Tokeny` i `Stan` (aktualizacja, audyt, uwagi, brak źródła), sortowane kliknięciem nagłówka. Wiersz ma jedną linię; „bez tagów” zniknęło. Szczegóły skilla wymieniają znaleziska audytu i uwagi.
- **Aktualizacja zachowuje zmiany z biblioteki**: skill z Git zmieniony w bibliotece (w aplikacji, `agentbox edit`, przejęciem z projektu) jest przy aktualizacji scalany ze zmianami źródła plik po pliku, jak `git merge`. Te same linie zmienione po obu stronach to konflikt: skill zostaje bez zmian, a `agentbox update <skill> --overwrite` albo przycisk `Zastąp wersją ze źródła…` bierze wersję ze źródła.
- **Audyt przed przyjęciem aktualizacji**: podgląd aktualizacji pokazuje znaleziska audytu nowej wersji. Wersja z krytycznym znaleziskiem nie jest domyślnie zaznaczona, a `agentbox update` i `refresh` ją pomijają, dopóki nie podasz `--accept-audit`.
- **Nowe i usunięte skille w repozytoriach**: sprawdzenie aktualizacji wymienia skille dodane do repozytorium od ostatniego importu lub aktualizacji (`Dodaj` w podglądzie, `agentbox add <repo> --path <folder>`) oraz skille, których folderu repozytorium już nie ma (`Usuń z biblioteki…`, `agentbox delete`). Przeniesiony folder nie jest już błędem, który zatrzymuje `refresh`.
- **`agentbox lint [skill…]`**: brak nazwy lub opisu, opis za krótki, za długi albo ucinany przez Claude Code (1536 znaków), opis bez „kiedy użyć”, treść ponad 500 linii lub ok. 5000 tokenów, ukryte pliki.
- **`analyze`**: liczy też użycie skilli z logów Codexa (`~/.codex/sessions`) i porównuje listę skilli, którą Claude Code dostaje w sesji, z jego budżetem (`skillListingBudgetFraction`, domyślnie 1% okna).
- **`agentbox mcp check --live`**: uruchamia serwery STDIO i pyta serwery HTTP o narzędzia, liczy tokeny ich definicji i ostrzega, gdy serwer zmienił narzędzia od ostatniego przyjęcia (`--accept-tools`). W oknie: `Biblioteka → MCP → Sprawdź serwery`, ze stanem przy każdym serwerze.
- **Menu `Narzędzia`** w pasku menu: Biblioteka ⌘1, Projekty ⌘2, Ustawienia ⌘3, Sprawdź aktualizacje skilli ⌘U, Sprawdź stan projektów ⌘R, Synchronizuj wszystkie projekty ⌘⇧S, Odśwież bibliotekę i zsynchronizuj projekty ⌘⇧R, Historia operacji ⌘Y.
- **Odznaka przy `Biblioteka`** z liczbą aktualizacji i nowych skilli w repozytoriach; okno sprawdza aktualizacje samo co 12 godzin.
- **Git biblioteki i kopie MCP w oknie**: `Ustawienia → Ogólne → Git biblioteki` (włączenie, zapis z wypchnięciem, pobranie) i `Ustawienia → Backup i odzyskiwanie → Kopie plików MCP w projektach` (przywracanie).

### Zmieniono

- Skille z Git można edytować w aplikacji, dodawać do nich pliki i przejmować do nich zmiany z projektów i z Tego Maca — aktualizacja scali je ze źródłem.
- Skill napisany w Agentboxie pokazuje „Napisany w Agentboxie” zamiast ścieżki własnego folderu w bibliotece; skill, którego folder źródłowy zniknął, mówi „Źródło nie istnieje”, a jego aktualizacja zgłasza to wprost.
- `Odśwież bibliotekę i zsynchronizuj projekty` i `Historia operacji` przeniesiono z nieopisanego `⋯` w pasku narzędzi do menu `Narzędzia`.

### Poprawiono

- `agentbox audit` dla biblioteki z kilkudziesięcioma skillami trwał około dwóch minut; teraz poniżej sekundy, z tym samym wynikiem.

## [0.54.2] - 2026-12-07

### Poprawiono

- Synchronizacja projektu instaluje plugin Claude także wtedy, gdy `.claude/settings.json` już go deklaruje, ale Claude Code nie zainstalował go na tym Macu (np. projekt sklonowany z Gita albo deklaracja wpisana przez inne narzędzie). Dotąd sama deklaracja wystarczała, żeby plugin uznać za zainstalowany, i `claude plugin install` nigdy się nie uruchamiało. Podgląd i plakietka projektu liczą taki plugin jako brakujący.

## [0.54.1] - 2026-12-06

### Poprawiono

- Pusta lista dokumentów i dialog usuwania dokumentu nie mówią już o `CLAUDE.md`, którego Agentbox od 0.51.0 nie zapisuje w projektach.

## [0.54.0] - 2026-12-06

### Dodano

- **Kosz**: usunięty skill trafia z wpisem w katalogu do kosza biblioteki na 7 dni. Przywracasz go w `Ustawienia → Backup i odzyskiwanie → Kosz` albo `agentbox trash restore <skill>`; `agentbox trash list` i `trash empty`.
- **Kopie plików MCP**: przed każdą zmianą pliku MCP w projekcie jego poprzednia wersja trafia do `<biblioteka>/backups/mcp/` (20 na plik, 0600). `agentbox mcp backups [projekt]` i `agentbox mcp restore <id>`.
- **Audyt skilli**: `agentbox audit [skill…]` szuka groźnych wzorców (skrypty z sieci uruchamiane od razu, ukryte znaki, czytanie kluczy, nadpisywanie instrukcji agenta). Dodanie i aktualizacja skilli z Git robią audyt same i ostrzegają w komunikacie.
- **Token w zmiennej**: `agentbox mcp env <serwer> <klucz>` przenosi wskazaną wartość z `mcp.json` do `~/.config/agentbox/mcp.env` (0600); projekty dostają `${ZMIENNA}` zamiast tokenu.
- **Analiza**: `agentbox analyze [projekt] [--days 30]` — ile tokenów zajmują skille w każdym projekcie i ile razy były użyte według logów Claude Code; lista nieużywanych skilli biblioteki.
- **Kontrola MCP**: `agentbox mcp check` sprawdza zmienne, programy, adresy, przypisania i synchronizację serwerów bez ich uruchamiania.
- **Przejmowanie identycznych wpisów MCP**: wpis w `.mcp.json` albo `opencode.json` identyczny z tym, co zapisałby Agentbox, jest przejmowany zamiast blokować synchronizację.
- **Wbudowany skill `agentbox`**: `agentbox builtin-skill` dodaje skill do zarządzania Agentboxem z rozmowy.
- **`--json`** w poleceniach, które coś wypisują: `list`, `project list`, `project status`, `mcp list`, `mcp check`, `docs list`, `plugin list`, `trash list`, `analyze`, `audit`, `git status`, `mcp backups`. `mcp list --json` nie zawiera wartości.
- **Git biblioteki**: `agentbox git init|push|pull|status`. Do repozytorium trafiają tylko `skills/`, `catalog.json` i `docs.json`; projekty, wybory, `mcp.json` z tokenami, backupy i kosz zostają na tym Macu.

### Zmieniono

- Komunikaty o konflikcie wpisu MCP mówią „Agentbox” zamiast dawnej nazwy i podpowiadają, co zrobić.

## [0.53.0] - 2026-12-06

### Dodano

- Zbiorcze usuwanie serwerów MCP, dokumentów i pluginów Claude w Bibliotece: zaznacz kilka (⌘, ⇧) i wybierz `Usuń` w pasku zaznaczenia, `Usuń zaznaczone` pod prawym przyciskiem myszy albo naciśnij Delete — tak jak przy skillach. Lista pluginów pozwala teraz zaznaczyć kilka pozycji.
- `agentbox mcp server remove`, `agentbox docs delete` i `agentbox plugin remove` przyjmują kilka nazw naraz. Nieznana nazwa zatrzymuje całe polecenie, zanim cokolwiek zostanie usunięte.

## [0.52.0] - 2026-12-04

### Dodano

- `Ustawienia → Backup i odzyskiwanie → Eksport i import`: wybrane skille, serwery MCP, dokumenty i pluginy Claude zapisane do jednego pliku `.zip` i zaimportowane na innym komputerze. Przechodzą tagi, źródła Git skilli i wartości MCP. Elementy, które biblioteka już ma, są pomijane, chyba że zaznaczysz je do zastąpienia; zastąpione zachowują przypisania w projektach.
- `agentbox export <plik.zip>` i `agentbox import <plik.zip> [--replace] [--dry-run]` — to samo z terminala.

## [0.51.1] - 2026-12-04

### Dodano

- Adres repozytorium skilla z Git w szczegółach skilla jest linkiem do przeglądarki, a menu kontekstowe adresu ma `Kopiuj adres`.

## [0.51.0] - 2026-11-30

### Dodano

- `agentbox sync project <nazwa> --overwrite` i pole `Nadpisz te zmiany wersją z biblioteki` w podglądzie synchronizacji: świadome odrzucenie zmian zrobionych w projekcie.
- Usuwanie plików wyłączonego narzędzia z projektów: pytanie przy wyłączaniu, przycisk `Usuń pliki wyłączonych narzędzi z projektów…` oraz `agentbox tools … --clean`.
- `agentbox docs show <id>` wypisuje treść dokumentu.
- Nazwane pełne backupy: pole nazwy w `Backup i odzyskiwanie` i `agentbox backup create --name`. Nazwane kopie liczą się osobno (14), więc codzienne automatyczne ich nie wypychają.

### Zmieniono

- Skille projektu są w dwóch folderach zamiast czterech: `.claude/skills` i wspólny `.agents/skills`, który czytają Codex, OpenCode i Vibe. Pierwsza synchronizacja usuwa kopie Agentboxa z `.codex/skills`, `.opencode/skills` i `.vibe/skills`; własne skille w tych folderach zostają. Katalogi użytkownika (`Ten Mac`) bez zmian.
- Repozytorium, które ignoruje dotychczasowe foldery skilli, dostaje `.agents/skills/` w lokalnym `.git/info/exclude`.
- Agentbox nie zapisuje już `CLAUDE.md` w projektach: Claude Code od 2.1.277 czyta `AGENTS.md` sam. Pierwsza synchronizacja usuwa wygenerowany wcześniej import, a potem nie rusza tego pliku. W projekcie z własnym `CLAUDE.md`, `.claude/CLAUDE.md`, `CLAUDE.local.md` albo `CLAUDE.md` w folderze wyżej dopisz `@AGENTS.md` samodzielnie — inaczej Claude Code pominie `AGENTS.md`.
- `sync all`, `refresh` i synchronizacja w oknie pomijają zablokowany projekt z podanym powodem i synchronizują pozostałe, zamiast zatrzymywać wszystko. Polecenia kończą się wtedy kodem 1.
- `__pycache__` nie jest częścią skilla: nie jest kopiowany do biblioteki przy imporcie i nie liczy się jako zmiana.

### Usunięto

- `agentbox docs assign`, `mcp assign` i `plugin assign` — to samo robi `agentbox project set --docs/--servers/--plugins`. Wywołane bez opcji czyściły wybór projektu i zgłaszały sukces.
- Martwy kod po 0.49.0: sprzątanie „odznaczonych” narzędzi w synchronizacji, pola tagów w wyborze (czyta je już tylko migracja starych bibliotek) i nieosiągalne gałęzie Vibe.

### Naprawiono

- Synchronizacja po cichu nadpisywała skill i wpis MCP zmieniony w projekcie. Taki projekt jest teraz blokowany przed zapisem, tak jak przy zmienionym `AGENTS.md`. Dotyczy to także zmiany po obu stronach, odznaczonego skilla i zmiany folderu projektu.
- Zakładka `Wybór` i `Ten Mac` gubiły niezapisane zaznaczenia po przejściu do innej zakładki lub projektu, a `Zapisz` oraz `Nazwa i folder…` nadpisywały wybór zmieniony w międzyczasie w terminalu.
- Projekt, do którego ścieżka prowadzi przez dowiązanie (np. `/private/tmp`), był blokowany jako „poza projektem”, dopóki folder skilli nie istniał.
- Powód blokady nie jest już pokazywany w inspektorze dwa razy.

## [0.50.0] - 2026-11-29

### Dodano

- `agentbox project set` przyjmuje `--add-skills`, `--remove-skills`, `--add-servers`, `--remove-servers`, `--add-plugins` i `--remove-plugins`: dodają lub usuwają pojedyncze elementy w jednym albo kilku projektach i zostawiają resztę wyboru każdego z nich. To samo co zaznaczanie i odznaczanie w `Zmień wybór…`.
- `agentbox project root-add … --gitignore on|off` — ustawienie `.gitignore` dla każdego dodanego projektu, jak pole w `Dodaj wiele`.

### Zmieniono

- `Zmień wybór…` dla kilku zaznaczonych projektów zaczyna od tego, co mają wszystkie, i zapisuje tylko zmianę: zaznaczony element trafia do każdego projektu, odznaczony znika z każdego, a reszta wyboru każdego projektu zostaje. Dokument zmienia się tylko po wybraniu innego, `.gitignore` tylko po przełączeniu pola.

### Naprawiono

- `Zmień wybór…` zapisywał wszystkim zaznaczonym projektom cały wybór pierwszego z nich, razem z ustawieniem `.gitignore` — projekty traciły własne skille, serwery, dokument i pluginy.
- Pole `.gitignore` w `Dodaj wiele` nie działało od 0.49.0: projekty dodane z folderu dostawały zawsze „nie”.
- Migracja biblioteki sprzed 0.47.0 bierze ustawienie `.gitignore` z folderu także dla projektu, który miał zapisaną własną wartość — tak jak czytała to wersja 0.45.x.

## [0.49.1] - 2026-11-29

### Naprawiono

- Formularz wyboru projektu, edycja zbiorcza oraz arkusze dodawania projektu nie blokują już przycisku zapisu, gdy projekt nie ma jeszcze wpisu narzędzi w `selections.json` (narzędzia są ustawieniem całego Maca i nie da się ich wybrać w formularzu).
- `agentbox project set` dla wielu projektów zmienia tylko podane opcje (`--skills`, `--servers`, `--docs`, `--plugins`, `--gitignore`), zostawiając pozostałe pola każdego projektu bez zmian zamiast kopiować cały wybór z pierwszego projektu.
- Serwer pominięty przez Mistral Vibe (np. SSE) nie blokuje już synchronizacji śledzonego w Git pliku `.vibe/config.toml` przez lokalne wartości, skoro nie trafia do tego pliku.
- CLI odrzuca nieznane i usunięte flagi (np. `--tools`, `--tags`) błędem użycia zamiast je po cichu ignorować; `agentbox project root-add` obsługuje cały zestaw opcji wyboru (`--skills`, `--servers`, `--docs`, `--plugins`), zgodnie z instrukcją CLI.
- Usunięto martwy kod po funkcjach wycofanych w 0.49.0 (`projectDefaults`, ręczne usuwanie pluginów w rdzeniu) oraz uaktualniono `docs/CLI.md`, `docs/USER_GUIDE.md` i `AGENTS.md`.

## [0.49.0] - 2026-11-29

Wydania 0.46.0–0.49.0 opisane w tym wpisie ukazały się razem jako 0.49.0: uproszczenie modelu (foldery jako grupy, wybór wprost, narzędzia globalnie) i usunięcie funkcji bez użycia.

### Zmieniono

- Klienci (`claude`, `codex`, `opencode`, `vibe`) są jednym ustawieniem Maca w `Ustawienia → Używane narzędzia`. Wybór narzędzi znika z formularzy projektów, folderów, Tego Maca i domyślnych, a `resolved.tools` bierze pełną listę włączonych klientów. Po aktualizacji projekty bez Vibe dostają `.vibe/` (wariant A), a każdy wybór zapisuje pełną listę klientów, więc wersja 0.48.x czyta ten sam zestaw.
- Vibe pomija serwery, których nie umie zapisać (stdio ze zmiennymi systemowymi, więcej niż jeden nagłówek HTTP, SSE) zamiast blokować cały projekt; pozostali klienci dostają je normalnie.
- Lista skilli ma jedno grupowanie — po repozytorium (`właściciel/repo`) — bez menu `Grupuj i sortuj`. Wyszukiwanie i filtr tagu zostają.
- `Backup i odzyskiwanie` ma jedną listę `Przywróć stan z…` łączącą snapshoty i pełne backupy; automatyzacja to jedno pole wyboru. Oba mechanizmy w rdzeniu zostają.
- Wybór projektu, folderu i Tego Maca to lista wybranych elementów. Tagi na skillach, serwerach i dokumentach służą już tylko do filtrowania i wyszukiwania; w formularzu `Zaznacz wszystkie z tagiem` zaznacza pasujące elementy raz, bez zapamiętywania tagu.
- Folder nadrzędny jest tylko grupą na liście projektów i miejscem, w którym Agentbox wypatruje nowych podfolderów. Każdy projekt ma własny wybór skilli, serwerów MCP, dokumentu i pluginów — także projekt dodany z folderu, który dostaje kopię formularza.
- Wspólną zmianę dla wielu projektów robi edycja zbiorcza: zaznacz projekty → `Zmień wybór…`, albo `agentbox project set <projekt…> …` z kilkoma nazwami. Zapis jest jeden, ze snapshotem biblioteki.

### Usunięto

- Wybór narzędzi w projektach, folderach i Tym Macu oraz `--tools` w `project add`, `project set`, `project root-add` i `sync global`. `Domyślne dla nowych projektów` (`project defaults`, `project add --defaults`, edytor w Ustawieniach) i `project add-tool` znikają — po etapach 1–2 trzymały już tylko narzędzia.
- `Edytuj całą konfigurację` MCP (widok `MCPBulkJSONView`). Import JSON, edycja JSON pojedynczego serwera i `agentbox mcp export` zostają.
- Ręczna instalacja i usuwanie pluginów Claude w inspektorze (`Zainstaluj plugin Claude ręcznie…`, `Usuń` przy zainstalowanym pluginie) oraz `plugin installed|install|uninstall`. Definicje w bibliotece, wybór i instalacja przy synchronizacji zostają; ręcznie robi się to w Claude Code (`/plugin`). Lista `Zainstalowane przez Claude Code` zostaje jako diagnostyka.
- Przypisywanie skilli i serwerów tagiem oraz wykluczenia skilli (`skillTags`, `serverTags`, `excludedSkillIDs`, „odznacz skill wciągnięty tagiem”), a także tagi dokumentów i wynikający z nich konflikt „więcej niż jeden dokument pasuje”. CLI: `--tags`, `--exclude`, `--server-tags` i `--doc-tags` w `project set`, `mcp assign`, `docs assign`, `sync global` i `project root-add`. Liczba „miejsc” w `Tagi…` znika — tag nie przypisuje już niczego.
- Dziedziczenie ustawień z folderu nadrzędnego: przełącznik `Ustawienia: Z folderu / Własne`, `Ustawienia folderu…` w roli wyboru, `Wspólne ustawienia…`, `Usuń wspólne ustawienia folderu…`, kolumnę `Wyjątki`, plakietkę `Własne ustawienia` i promowanie projektu przy klikaniu serwera w `Serwery klientów` (arkusz usunięty w 0.46.0). CLI: `project own`, `project follow`, `project root-adopt`, `project root-remove` oraz opcje wyboru w `project root-set`.
- Nowy podfolder z obserwowanego folderu dostaje pusty wybór.
- `Serwery klientów…` (`Wyłącz wszędzie`, `Włącz wszędzie`, `Wyłączaj w nowych projektach i folderach`) i całą gałąź `agentbox mcp global`. Agentbox nie czyta już `~/.codex/config.toml` ani `~/.claude.json`, nie dopisuje `enabled = false` do `.codex/config.toml` ani `disabledMcpServers` do `.claude/settings.local.json` i nie wyklucza tego drugiego pliku w `.git/info/exclude`. Globalny serwer wyłącza się w samym kliencie. Funkcja miała 0 użyć, a pól `projectDisabledGlobalServers` i `defaultDisabledGlobalServers` w `mcp.json` nie zapisuje już żadna wersja.

### Naprawiono

- Biblioteka sprzed 0.48.0 otwiera się z tym samym wyborem: tag jest rozwijany do listy elementów, które wciągał, a wykluczenia są odejmowane. Gdy stary tag dokumentu pasował do dwóch dokumentów, migracja zatrzymuje się z nazwami obu, zamiast wybierać jeden.
- Biblioteka sprzed 0.47.0 otwiera się z tym samym wyborem: projekt, który korzystał z ustawień folderu, dostaje ich kopię, ustawienie `.gitignore` i jest oznaczany jako mający własne ustawienia. Zapisuje się to przy pierwszym zapisie, a wersja 0.45.x czyta taką bibliotekę bez zmian w projektach.
- `selections.json` nie trzyma już wpisów projektów i folderów, których nie ma w `projects.local.json` (16 takich osieroconych wpisów zawyżało liczniki w `Tagi…`). Osierocone klucze są pomijane przy odczycie, a następny zapis usuwa je z pliku.

## [0.45.1] - 2026-11-29

### Zmieniono

- Biblioteka otwarta przez `SKILLBOX_HOME` nie synchronizuje Tego Maca — ani w oknie, ani przez `agentbox sync global`. Katalogi użytkownika są prawdziwe, więc synchronizacja z biblioteki testowej usunęłaby z nich skille Twojej biblioteki. Odmowa następuje przed jakimkolwiek zapisem, także wyboru; podgląd i `--dry-run` działają.

## [0.45.0] - 2026-11-29

### Dodano

- `agentbox library` (folder biblioteki i skąd się bierze) i `agentbox library move <folder>` — to samo co `Ustawienia → Folder biblioteki`.
- Pomoc dla każdego polecenia i grupy: `agentbox <grupa> --help`, `agentbox <grupa> <polecenie> --help`; pomoc grupy wypisuje po jednym poleceniu na linię z opisem.
- Podpowiadanie poleceń w zsh: `source <(agentbox completion zsh)`.
- Okno otwiera bibliotekę z `SKILLBOX_HOME`, tak jak CLI (`open -n -a Agentbox --env SKILLBOX_HOME=<folder>`), i wtedy nie zapisuje historii operacji ani nie pozwala zmienić folderu biblioteki (jak `agentbox library move` przy ustawionej zmiennej).

### Zmieniono

- Folder biblioteki ma jeden zapis, `~/.config/agentbox/root`, wspólny dla okna i CLI. Wybór trzymany dotąd w ustawieniach okna przenosi się tam przy pierwszym uruchomieniu; gdy oba zapisy się różniły, wygrywa plik, a historia operacji to odnotowuje.
- README skrócone do opisu, instalacji i budowania; szczegóły są w instrukcji użytkownika i instrukcji CLI.

### Usunięto

- Kreator `Z opisu przez AI…` (OpenAI) w `Dodaj serwer`. Konfigurację z instrukcji albo od asystenta AI wklej przez `Wklej JSON…`. Zapisany wcześniej klucz zostaje w pęku kluczy, dopóki go nie usuniesz: `security delete-generic-password -s Agentbox -a openai-api-key`.

### Naprawiono

- `agentbox global` bez polecenia mówiło „Nieznana komenda” zamiast wypisać pomoc grupy.
- Okno uruchomione poza pakietem `.app` nie pokazuje już alertu „Unable to Check For Updates”.
- Pusty panel MCP i pusty panel Dokumentów nie spychają już paska z zakładkami na środek okna.

## [0.44.0] - 2026-11-29

### Dodano

- CLI robi to samo co okno w ustawieniach projektów: `project own` / `project follow` (przełącznik `Ustawienia: Z folderu / Własne`), `project root-set` i `project root-remove` (ustawienia folderu nadrzędnego), `project defaults` (domyślne ustawienia nowych projektów) i `project add --defaults`.
- `project set` przyjmuje `--tools`, `--exclude`, `--servers`, `--server-tags`, `--docs`, `--doc-tags`, `--plugins`, `--gitignore on|off`, `--name` i `--path`.
- CLI: `edit <skill> --file`, `delete` z kilkoma skillami, `docs edit` i `docs usage`, `mcp import` / `mcp export`, `mcp server enable|disable|duplicate|tag|edit`, `mcp usage`, `plugin set|installed|install|uninstall`, `backup list|create|restore|delete`, `snapshot list|restore` oraz `sync global --exclude`.

### Zmieniono

- Grupowanie skilli `Repozytorium` nazywa grupę `właściciel/repo` (np. `anthropics/skills`) zamiast samej nazwy repozytorium.
- `project set` zmienia tylko to, co podasz: samo `--tags` nie czyści już skilli wybranych wprost, a polecenie bez opcji niczego nie zmienia.
- Przełączenie projektu na własne ustawienia zapisuje się jednym zapisem w rdzeniu (to samo w oknie i w CLI), razem z wyłączonymi globalnymi serwerami MCP folderu.

### Naprawiono

- Zmiana grupowania w liście skilli nie układa już wierszy w złych miejscach (ten sam skill dwa razy, nagłówek grupy na skillu). Grupy są teraz zwykłymi wierszami ze strzałką zwijania.

## [0.43.0] - 2026-11-20

### Dodano

- Ten Mac: skill poprawiony wprost w katalogu użytkownika (np. `~/.claude/skills`) jest wykrywany jak zmiana w projekcie. Inspektor `Ten Mac` ostrzega, że synchronizacja go nadpisze, i oferuje `Przejmij zmiany do biblioteki…`; w CLI `agentbox global adopt-changes [--yes]`, a `sync global --dry-run` dopisuje ostrzeżenie.

### Zmieniono

- `sync global` nie przepisuje klienta, którego kopie już odpowiadają bibliotece.
- Sprawdzanie stanu projektów czyta każdy skill z biblioteki raz na całe sprawdzenie.

## [0.42.3] - 2026-11-20

### Naprawiono

- Plik skilla inny niż `SKILL.md` (np. `scripts/*.py`) zmieniony wprost w folderze biblioteki oznacza kopie jako nieaktualne: `sync global`, `sync project` i `sync all` z `--dry-run`, podgląd synchronizacji oraz stan Tego Maca w oknie pokazują `~1`. Wcześniej podgląd opierał się tylko na dacie zmiany w katalogu i pokazywał `~0`.

## [0.42.2] - 2026-11-12

### Naprawiono

- `agentbox refresh` wymienia każdy skill, którego nie udało się sprawdzić, a nie tylko pierwszy, i dopisuje, że niczego nie zmieniono.
- Gdy autor repozytorium przeniósł folder skilla, sprawdzanie aktualizacji (CLI i okno) mówi „w repozytorium nie ma już folderu `skills/…`” zamiast systemowego „The file … couldn't be opened”.

## [0.42.1] - 2026-11-10

### Naprawiono

- `AGENTS.md` (i plik instrukcji Tego Maca) zmieniony na dysku od ostatniej synchronizacji nie jest już po cichu nadpisywany ani usuwany. Synchronizacja i `Usuń pliki Agentbox` zatrzymują się z komunikatem; wystarczy przenieść zmianę do dokumentu w bibliotece albo usunąć plik. Projekty zsynchronizowane starszą wersją zyskują tę ochronę po pierwszej synchronizacji.
- Tego samego folderu nie można już dodać jako dwóch projektów ani przenieść projektu do folderu innego projektu — takie projekty usuwały sobie nawzajem pliki.
- CLI: `project set --skills`, `docs assign --docs` i `sync global --skills/--docs` odrzucają nieznany identyfikator i niczego nie zmieniają, tak jak `mcp assign`.
- CLI: `sync global --tools …` podane bez innych opcji zmienia wybór narzędzi zamiast być ignorowane; `agentbox add git@host:użytkownik/repo` (bez `.git`) jest rozpoznawane jako adres Git.
- Uszkodzony `.claude/settings.json` projektu blokuje projekt z komunikatem, zamiast być czytany jako „brak pluginów” i uruchamiać instalację przy każdej synchronizacji.
- Pełne backupy: oprócz 14 najnowszych zostaje najnowszy z każdego z ostatnich 7 dni, więc seria aktualizacji skilli jednego dnia nie wypycha wszystkich starszych.

## [0.42.0] - 2026-11-06

### Dodano

- Globalny dokument dla `Ten Mac`: wybrany dokument z biblioteki trafia w całości do plików instrukcji użytkownika — `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, `~/.config/opencode/AGENTS.md` i `~/.vibe/AGENTS.md` — dla zaznaczonych narzędzi. Podgląd pokazuje każdy plik, a synchronizacja zapisuje dokument razem ze skillami w jednej transakcji: błąd cofa i skille, i dokumenty. Odznaczenie dokumentu albo narzędzia usuwa tylko plik zapisany przez Agentbox; własny plik o innej treści zatrzymuje synchronizację z komunikatem. CLI: `agentbox sync global --docs <id>` (także `--doc-tags`, `--no-doc`).

### Zmieniono

- Pusty `AGENTS.md` w projekcie (i pusty plik instrukcji Tego Maca), którym Agentbox jeszcze nie zarządza, jest przejmowany zamiast zgłaszać konflikt — nie ma w nim czego stracić.

## [0.41.0] - 2026-11-05

### Dodano

- Wyszukiwanie w `Biblioteka` przeszukuje także treść `SKILL.md` i tekst dokumentów; wiersz znaleziony tylko po treści ma oznaczenie `w treści`.
- `Tagi…` w Bibliotece: lista tagów z liczbą skilli, serwerów, dokumentów i miejsc, które ich używają, oraz zmiana nazwy tagu wszędzie naraz — także w wyborach projektów, folderów, Tego Maca i domyślnych. Nazwa, która już istnieje, łączy oba tagi. CLI: `agentbox tags` i `agentbox tags rename <stary> <nowy>`.
- Historia operacji jest zachowywana między uruchomieniami (100 ostatnich wpisów, plik 0600 poza biblioteką), a każdy wpis ma przycisk kopiowania; jest też `Kopiuj wszystko`.
- Licznik przy `Projekty` w pasku bocznym: ile projektów czeka na synchronizację albo ma problem.
- Puste widoki podpowiadają pierwszy krok: dodanie skilla z dysku lub z Git, wklejenie konfiguracji MCP, nowy dokument, wskazanie folderu z repozytoriami.
- `agentbox --version`.
- Testy uruchamiają się automatycznie w GitHub Actions przy każdym pushu i pull requeście.

### Zmieniono

- `Dodaj serwer` w MCP to menu `Ręcznie…` / `Wklej JSON…` / `Z opisu przez AI…`; formularz ręczny otwiera się od razu, bez zakładki z jednym przyciskiem.
- Biblioteka pamięta ostatnio otwarty rodzaj wpisu.
- Snapshoty biblioteki: poza 10 ostatnimi zostaje najnowszy z każdego z ostatnich 7 dni.
- Sprawdzanie stanu projektów czyta każdy skill biblioteki raz na przebieg zamiast raz na projekt i klienta — przy 50 projektach z 20 skillami około dwa razy szybciej.
- Błędy, które nie dotyczą skilli (np. „projekt o nazwie … już istnieje”), nie zaczynają się już od „Nieprawidłowy skill”.

### Naprawiono

- `docs/USER_GUIDE.md`: zdublowany wiersz `Ustawienia` w tabeli nawigacji i powtórzony numer kroku w `Pierwsze uruchomienie`.

## [0.40.0] - 2026-11-05

### Zmieniono

- `Dodaj i synchronizuj…` przy wykrytych podfolderach (baner i lista) dodaje projekty i otwiera podgląd synchronizacji, zamiast synchronizować je od razu bez pokazania ścieżek i zmian. Nieudana synchronizacja któregoś projektu jest teraz błędem w historii, a nie zielonym wpisem.
- CLI: błąd użycia (nieznana komenda, brak podkomendy lub argumentów) kończy się kodem `2` ze składnią na standardowym wyjściu błędów, zamiast wypisywać pomoc z kodem `0`.

### Naprawiono

- Gdy akcja się udała, a odświeżenie okna po niej nie, historia operacji zapisywała treść błędu jako zielony wpis sukcesu. Teraz sukces ma tekst akcji, a błąd odświeżenia jest osobnym wpisem błędu.
- Zmiana folderu biblioteki: błąd trafia do historii operacji. Przy niedostępnej bibliotece wskazanie pustego folderu nie tworzy już nowej, pustej biblioteki z komunikatem „skopiowana”. Nieudane kopiowanie sprząta wybrany folder, a błąd na ostatnim kroku nie zostawia okna w połowie przełączonego.
- Zmiana folderu projektu czyści stary folder i zapisuje nowy rekord w jednej transakcji — nieudany zapis przywraca pliki w starym folderze.
- Pełny backup z nieczytelnym `backup.json` jest widoczny na liście jako uszkodzony, zamiast znikać.
- Uszkodzone `~/.claude.json` lub `~/.codex/config.toml` jest zgłaszane w `Serwery klientów`, zamiast wyglądać jak brak serwerów globalnych. Tak samo uszkodzone ustawienia pluginów Claude, manifest MCP projektu i nieczytelny katalog skilli projektu są błędem, a nie pustą listą.
- Nieczytelny `~/.config/agentbox/root` nie otwiera już po cichu domyślnej biblioteki — ani w aplikacji, ani w CLI.
- `agentbox new|docs new --file -` odrzuca dane, które nie są UTF-8, zamiast tworzyć pusty skill lub dokument.
- `agentbox project root-adopt` znajduje projekty także wtedy, gdy folder podano przez dowiązanie symboliczne.
- Przywracanie snapshotu i pełnego backupu oraz usuwanie backupu sprawdzają ścieżkę po rozwiązaniu dowiązań symbolicznych.
- Kopia ratunkowa synchronizacji projektu powstaje z uprawnieniami 0700, jak pozostałe kopie mogące zawierać token.
- Drobne: nieudana obserwacja folderu biblioteki jest zgłaszana w historii; eksport konfiguracji MCP pokazuje błąd zamiast pustego edytora; podgląd pliku, którego nie da się odczytać, mówi o tym zamiast pokazywać pusty plik; pozostałość po podmianie skilla w projekcie jest zgłaszana; ścieżka projektu musi być folderem także w CLI.

## [0.39.2] - 2026-10-28

### Naprawiono

- Przewijanie formularza wyboru (zakładka `Wybór` w inspektorze i pozostałe formularze) nie odskakuje już w górę przy długiej liście skilli lub serwerów MCP.

## [0.39.1] - 2026-10-24

### Zmieniono

- Formularz wyboru (inspektor, nowy projekt, folder, domyślne, Ten Mac) ma pole `Szukaj skilli i serwerów MCP`, które zawęża obie listy bez zmiany zaznaczeń. Nagłówki list pokazują `wybrane N z M`, także gdy filtr chowa część pozycji.
- Lista skilli w formularzu nie ma już własnego paska przewijania — przewija się razem z całym formularzem, jak lista serwerów MCP.
- `Skille`, `Serwery MCP`, `Pluginy Claude` i `Więcej opcji` w formularzu wyboru są zwijanymi sekcjami. Nagłówek każdej mówi, ile jest wybrane i przez jakie tagi; zwinięte sekcje są zapamiętywane.
- Inspektor projektu ma dwie zakładki zamiast trzech. Pluginy zainstalowane przez Claude Code są na końcu `Przeglądu` (tylko gdy jakieś są), a ręczna instalacja otwiera się z menu `⋯` w nagłówku inspektora jako osobne okno, które zostaje otwarte przy błędzie.

## [0.39.0] - 2026-10-24

### Zmieniono

- Projekty mają inspektor po prawej stronie. Zaznaczony projekt pokazuje w nim status, przełącznik `Z folderu / Własne` i trzy zakładki: `Przegląd` (co dostaje i dlaczego), `Wybór` (przypisania z przypiętym `Zapisz`/`Przywróć`) i `Pluginy` (co Claude Code ma zainstalowane, instalacja ręczna). Zastępuje to osobne okna `Konfiguracja i pochodzenie…`, `Pluginy Claude…` oraz wybór w `Edytuj…`, który teraz zmienia tylko nazwę i folder (`Nazwa i folder…`). Zmiana wyboru projektu dziedziczącego z folderu zmienia folder — inspektor mówi, ile projektów obejmie.
- `Ten Mac` jest pierwszym wierszem tabeli projektów, ze statusem synchronizacji skilli globalnych. Jego inspektor łączy dawne `Więcej → Skille we wszystkich sesjach…` i `Serwery klientów…`.
- `Domyślne dla nowych projektów` przeniesiono z paska nad tabelą do `Ustawienia → Ogólne`. Formularze `Dodaj projekt` i `Dodaj wiele` mają przełącznik `Zacznij od: Domyślne ustawienia / Pusty wybór`.
- Wykluczenia bez osobnej sekcji: skill wciągnięty tagiem ma przy nazwie ten tag, a odznaczenie go pomija skill w tym miejscu; ponowne zaznaczenie cofa wykluczenie. Tagi są nad listą skilli, a dokument i `.gitignore` są w zwiniętym `Więcej opcji`, którego nagłówek pokazuje ich wartości.
- Przycisk `Synchronizuj` pojawia się w wierszu tylko przy projekcie ze zmianami; wiersze aktualne i nagłówki grup mają sam status i menu `⋯`.
- `Biblioteka`: skille, serwery MCP, dokumenty i pluginy zaznacza się natywnie (klik, ⌘, ⇧) zamiast kolumny pól wyboru. Kilka zaznaczonych skilli zamienia podgląd w akcje zbiorcze; Delete pyta o usunięcie.
- Krótsze opisy i komunikaty potwierdzeń w całej aplikacji; szczegóły przeniesiono do podpowiedzi i instrukcji użytkownika.

## [0.38.1] - 2026-10-23

### Naprawiono

- Kliknięcie nagłówka grupy w `Biblioteka → Skille` zamykało podgląd skilla, a lista zjeżdżała na środek okna i spychała panel podglądu za prawą krawędź. Nagłówka grupy nie da się już zaznaczyć, otwarty skill zostaje, a oba panele zawsze wypełniają wysokość okna.

## [0.38.0] - 2026-10-23

### Naprawiono

- Grupy skilli o tej samej nazwie co jedyny skill w środku (np. „miodkuj”) dało się rozwinąć, ale nie zwinąć — strzałka trafiała w wiersz skilla. To samo groziło skillom w kilku grupach tagów naraz.

### Zmieniono

- Projekty są natywną tabelą: zmienna szerokość kolumn, zaznaczanie jak w Finderze (klik, ⌘, ⇧, ⌘A, strzałki) zamiast pól wyboru, dwuklik otwiera konfigurację, Delete pyta o usunięcie zaznaczonych, prawy przycisk działa na zaznaczeniu.
- Skille, serwery MCP i dokumenty zaznacza się natywnie — strzałki i VoiceOver przechodzą po liście; serwer i dokument otwiera dwuklik albo Return, a prawy przycisk pokazuje ich menu.
- Dostępność: pola wyboru, menu „…” i przyciski tagów mają nazwy dla VoiceOver; powód blokady projektu jest dostępny bez najeżdżania myszą; tekst nie jest mniejszy niż `caption`.
- Wyszukiwanie ignoruje polskie znaki i wielkość liter: „zrodla” znajduje „źródła”.
- Daty w Ustawieniach i historii operacji formatuje system.
- Kod aplikacji jest podzielony na foldery według funkcji, jeden typ na plik, a stan okna korzysta z `@Observable`.

## [0.37.0] - 2026-10-23

### Zmieniono

- `Synchronizuj wszystkie` (w aplikacji i `agentbox sync all`) pomija projekty bez folderu i wymienia je, zamiast zatrzymywać synchronizację wszystkich pozostałych. Synchronizacja grupy i zaznaczonych projektów robi to samo.
- Kolumna `Wyjątki` nie powtarza tagów, które ma cała grupa (np. `#seo` z folderu).
- Usunięcie wspólnych ustawień folderu przeszło z ikony kosza do menu „…” w nagłówku grupy, z pełną nazwą akcji.
- Liczby mają poprawną polską odmianę w całej aplikacji i CLI: „1 dokument”, „2 projekty”, „5 serwerów MCP”.
- Skille: grupy są domyślnie rozwinięte i zapamiętywane; podgląd SKILL.md pokazuje opis i sformatowaną treść zamiast surowego pliku; tagi to pastylki zapisywane od razu (× usuwa, Enter dodaje, „+” podpowiada używane).
- MCP i Dokumenty: pod nazwą widać, co serwer uruchamia (polecenie i pakiet albo sam host adresu — bez argumentów i tokenów) oraz gdzie jest używany; kliknięcie wiersza otwiera szczegóły zamiast osobnego przycisku.
- Ustawienia: bez zdublowanego tytułu, z ograniczoną szerokością; snapshoty pokazują czas względny („5 minut temu”), a informacja o pełnym backupie mówi wprost, kiedy powstał ostatni.

## [0.36.0] - 2026-10-23

### Dodano

- Wyszukiwarka projektów (nazwa lub ścieżka) i filtr `Wszystkie · Do synchronizacji · Problemy` z licznikami.
- Zaznaczanie wielu projektów — pole wyboru przy projekcie i przy nagłówku grupy — z paskiem akcji: `Synchronizuj`, `Ustawienia folderu` (przełącza projekty z własnymi ustawieniami na ustawienia folderu) i `Usuń`. Te same akcje pod prawym przyciskiem myszy.
- Menu pod prawym przyciskiem myszy na każdym projekcie.
- Nagłówek grupy pokazuje liczbę projektów do synchronizacji i z problemem oraz przycisk `Synchronizuj grupę`.

### Zmieniono

- Wiersz projektu zajmuje jedną linię: ścieżka stoi obok nazwy.
- Kolumna `Zawartość` stała się `Wyjątki` i pokazuje tylko to, czym projekt różni się od reszty grupy.
- `Synchronizuj` jest niebieski tylko przy projektach, które mają coś do zapisania; „Aktualny” jest wyciszony.
- W grupie najpierw stoją projekty wymagające uwagi.
- Zwinięte grupy są zapamiętywane po ponownym uruchomieniu.

## [0.35.0] - 2026-10-23

### Dodano

- `agentbox project remove-missing [--yes]` — odpowiednik `Usuń projekty bez folderu…` w CLI. Bez `--yes` wypisuje projekty bez folderu, z `--yes` usuwa je z Agentbox jednym zapisem.

## [0.34.0] - 2026-10-23

### Dodano

- `Więcej → Usuń projekty bez folderu…` w zakładce Projekty usuwa z Agentbox naraz wszystkie projekty oznaczone jako `Brak folderu`. Agentbox sprawdza dysk w chwili usuwania, niczego nie kasuje z dysku i robi jeden snapshot biblioteki.

## [0.33.0] - 2026-10-19

### Dodano

- `agentbox project add-tool <narzędzie>` dodaje klienta do wszystkich folderów nadrzędnych i projektów z własnymi ustawieniami naraz — np. `agentbox project add-tool vibe` po aktualizacji do 0.32.0. Projekty podążające za folderem dostają go przez folder. Polecenie niczego nie synchronizuje; pliki powstają przy następnej synchronizacji.

## [0.32.0] - 2026-10-19

### Dodano

- Obsługa Mistral Vibe. Skille trafiają do `.vibe/skills/` w projekcie i do `~/.vibe/skills` globalnie, a serwery MCP do bloku `[[mcp_servers]]` w `.vibe/config.toml`, który dopisuje się do reszty ustawień projektu i nie zmienia ich. Synchronizacja zatrzymuje się, zamiast zapisać serwer, który w Vibe nie zadziała: serwer STDIO odwołujący się do zmiennej systemowej (Vibe jej nie przekazuje), serwer SSE oraz serwer HTTP z więcej niż jednym nagłówkiem ze zmiennej. `.vibe/config.toml` trafia do `.git/info/exclude`. Istniejące projekty nie dostają Vibe same — zaznacz go w ustawieniach projektu albo folderu.
- `Ustawienia → Ogólne → Używane narzędzia`: wybór klientów, z których korzystasz na tym Macu. Wyłączony klient znika z edytorów, a synchronizacja go pomija, nie zapisując ani nie usuwając jego plików; projekty zachowują go w swoich ustawieniach. W CLI: `agentbox tools [set claude,codex]`.

### Zmieniono

- Bez `--tools` polecenia `project add`, `project root-add` i `sync global` biorą klientów włączonych w ustawieniach zamiast stałej listy `claude,codex,opencode`. Nieznana nazwa w `--tools` jest teraz błędem; dotąd była pomijana bez słowa.

### Uwagi

- Serwera logującego się przez OAuth nie przypisuj w Agentbox do projektu z Vibe — dodaj go w Vibe poleceniem `vibe mcp add <url>`. Wpis z projektu nie ma danych logowania, a zastąpiłby globalny wpis o tej samej nazwie.
- Gdy Vibe zostanie zaznaczony w którymkolwiek projekcie, folderze albo wyborze globalnym, wersje starsze niż 0.32.0 nie odczytają już biblioteki. Przed powrotem do starszej wersji odznacz Vibe albo przywróć snapshot sprzed zmiany.

## [0.31.0] - 2026-10-17

### Dodano

- Skill zapisany bezpośrednio w folderze `skills/` biblioteki — np. przez asystenta AI — jest wykrywany i pokazywany na banerze nad listą skilli z przyciskiem `Dodaj do biblioteki`. Dotąd taki folder był dla Agentbox niewidoczny, bo nie miał wpisu w `catalog.json`. Folder z niepoprawną nazwą, z polem `name` innym niż nazwa folderu albo będący dowiązaniem symbolicznym zostaje na banerze z opisem problemu. W CLI: `agentbox adopt-library [--yes]`.

## [0.30.3] - 2026-10-16

### Naprawiono

- `CLAUDE.md`, który powtarza tylko treść przypisanego dokumentu, synchronizacja zastępuje samym `@AGENTS.md` zamiast dopisywać do niego import. Tak zostawał plik po przeniesieniu własnego `CLAUDE.md` do biblioteki, a Claude Code wczytywał wtedy tę samą treść dwa razy. Projekty, w których import już został dopisany do takiej kopii, naprawia kolejna synchronizacja.

## [0.30.2] - 2026-10-10

### Naprawiono

- CLI przyjmuje opcje także w zapisie `--nazwa=wartość`, którego używa `docs/CLI.md`. Dotąd `agentbox mcp server add … --args=-y,pakiet` zapisywało serwer bez argumentów i nie zgłaszało błędu; to samo dotyczyło `--env`, `--headers` i `--tags`.

## [0.30.1] - 2026-10-04

### Naprawiono

- Skill dodany z dysku dostaje identyfikator z pola `name` w nagłówku `SKILL.md`, a dopiero gdy go brak lub nie nadaje się na identyfikator — z nazwy folderu. Skill trzymany jako `mealie/SKILL/SKILL.md` trafiał do biblioteki jako „skill”. `--id` w CLI nadal ma pierwszeństwo.

## [0.30.0] - 2026-10-04

### Dodano

- Skill tworzony w aplikacji może mieć skrypty i inne pliki dodatkowe. Okno `Nowy skill` ma przycisk `Dodaj skrypty i pliki…`, a szczegóły skilla lokalnego — `Dodaj pliki…`. Folder trafia do skilla pod swoją nazwą (np. `scripts/`), plik — obok `SKILL.md`; uprawnienia, w tym bit wykonywalności, są zachowane. Zastąpienie istniejącego pliku wymaga potwierdzenia.
- Szczegóły każdego skilla, także z Git, pokazują listę plików dodatkowych z rozmiarem i oznaczeniem plików wykonywalnych oraz przycisk `Pokaż w Finderze`.
- CLI: `agentbox attach <skill> <plik|folder...> [--replace]` i `agentbox files <skill>`.

## [0.29.1] - 2026-09-29

### Zmieniono

- Własny `CLAUDE.md` projektu nie blokuje już synchronizacji całego projektu. Agentbox dopisuje na jego końcu oznaczony blok z importem `@AGENTS.md` i nie zmienia reszty pliku; plik, który już importuje `AGENTS.md`, zostaje nietknięty. Samo odblokowanie nie wystarczało: Claude Code czyta `AGENTS.md` bez importu tylko wtedy, gdy w projekcie nie ma żadnego `CLAUDE.md`. Odpięcie dokumentu i sprzątanie projektu usuwają wyłącznie dopisany blok.

## [0.29.0] - 2026-09-29

Wydanie z poprawkami z przeglądu kodu 0.28.0: sekrety MCP w plikach śledzonych przez Git, import skilli z repozytoriów i dowiązań, transport SSE.

### Bezpieczeństwo

- Synchronizacja nie zapisuje już wartości lokalnej (np. tokenu) do pliku MCP, który repozytorium już śledzi — `.git/info/exclude` takiego pliku nie chroni, więc kolejny `git commit -a` opublikowałby sekret. Projekt jest wtedy zablokowany z komunikatem, co zrobić. Odwołania `${ZMIENNA}` nadal są zapisywane.
- Wygenerowane pliki MCP w projektach są zapisywane z uprawnieniami `0600`.
- Edytor konfiguracji MCP nie twierdzi już, że wartości wyglądające na tokeny „zostają tylko na tym Macu” — automatycznej klasyfikacji nie ma od 0.18.0. Ostrzeżenie w podglądzie synchronizacji wyjaśnia, że exclude nie chroni plików śledzonych.
- `agentbox mcp preview` ostrzega, że pokazuje wartości wprost, łącznie z tokenami.

### Naprawiono

- Skill leżący w korzeniu repozytorium Git był importowany razem z jego `.git`, który trafiał do każdego projektu — Git zapisywał wtedy skill jako zagnieżdżone repozytorium i klony projektu nie dostawały jego treści. Import pomija `.git`, a synchronizacja nie kopiuje go do projektów także z bibliotek zapisanych przez starsze wersje.
- Dodanie lub przejęcie folderu skilla, który jest dowiązaniem symbolicznym, tworzyło w bibliotece dowiązanie zamiast kopii. Teraz kopiowana jest treść; dowiązania prowadzące poza skill są odrzucane, tak jak przy aktualizacjach.
- Edytor `SKILL.md` mógł po szybkim przełączeniu skilla otworzyć — i zapisać — treść poprzednio wybranego. Treść pamięta, do którego skilla należy, a nieczytelny plik nie trafia do edytora jako pusty tekst.
- Serwery MCP typu `sse` były importowane jako HTTP i zapisywane z niewłaściwym transportem. SSE jest teraz osobnym transportem, także w formularzu serwera.
- Nagłówek `Authorization: ${TOKEN}` bez `Bearer` był zapisywany z dopisanym `Bearer`, a `Bearer ${K}` w innym nagłówku tracił prefiks. Odwołaniem są teraz tylko te postacie, które renderery odtwarzają; pozostałe zostają dosłowne. Codex rozpoznaje `Authorization` bez względu na wielkość liter.
- Nakładka „pracuję” blokuje całe okno, więc druga operacja nie może wystartować w trakcie pierwszej.
- `Synchronizuj wszystko` sprawdza każdy projekt ponownie tuż przed zapisem, zamiast zapisywać plan wyliczony na początku całego przebiegu.
- Zmiana folderu projektu sprząta pliki Agentbox w starym folderze.
- `agentbox update <skill>` kończy się kodem błędu, gdy aktualizacja się nie powiodła.
- Komunikat o kopii zachowanej po nieudanym cofnięciu mówi, że leży ona w katalogu tymczasowym czyszczonym przez macOS.
- Arkusz nowych podfolderów zamyka się dopiero po udanej operacji, a nieudany odczyt wyboru pluginów blokuje zapis zamiast czyścić wybór.

## [0.28.0] - 2026-09-16

Wydanie domykające audyt bezpieczeństwa i trwałości danych: ochrona sekretów, transakcje biblioteki i uczciwe raportowanie błędów.

### Bezpieczeństwo

- Test klucza OpenAI używał prawdziwego wpisu z pęku kluczy i przy nieudanej asercji wypisywał jego wartość. Test działa teraz na jednorazowym koncie i nie pokazuje wartości. Zapis klucza sprawdza wynik operacji w pęku kluczy i aktualizuje istniejący wpis zamiast najpierw go usuwać, więc nieudany zapis nie kasuje poprzedniego klucza.
- Projekt położony wewnątrz większego repozytorium (np. pakiet w monorepo) dostaje wykluczenia wygenerowanych plików MCP w `.git/info/exclude`, zakotwiczone do swojego folderu. Wcześniej ochrona działała tylko wtedy, gdy `.git` leżał bezpośrednio w projekcie.
- Synchronizacja projektu z aktualnymi plikami nadal sprawdza i odtwarza wykluczenia Git — także po `git init` wykonanym po pierwszej synchronizacji.
- Sprzątanie katalogów backupów z wersji ≤0.7.0 nie podąża za dowiązaniem `.skillbox` poza projekt i odbywa się dopiero po udanej synchronizacji.

### Naprawiono

- `Przejmij z projektu` nie proponuje już zmiany wprowadzonej bezpośrednio w pliku biblioteki jako zmiany z projektu. Manifest `.skillbox.json` zapamiętuje sumę kontrolną zapisanej treści, a przejęcie odmawia zapisu, gdy biblioteka lub projekt zmieniły się od przygotowania listy.
- Przejęcie zmian, import lokalny, ponowny import z Git, przejęcie nowych skilli i zapis `SKILL.md` są transakcjami: błąd kolejnego kroku albo zapisu metadanych przywraca wszystkie katalogi i katalog skilli.
- Uszkodzony, nieobsługiwany lub zdublowany manifest skilli albo dokumentów zatrzymuje operację z komunikatem, zamiast być traktowany jak brak manifestu i nadpisany. Stary manifest z powtórzonym identyfikatorem nie kończy już procesu awaryjnie.
- Usunięcie przypisanego dokumentu odmawia, gdy pod nazwą `AGENTS.md`/`CLAUDE.md` stoi katalog, dowiązanie albo plik, którego nie da się odczytać jako tekst.
- Plik `AGENTS.md` identyczny z przypisanym dokumentem jest przejmowany z manifestem, więc projekt nie wisi w stanie „do synchronizacji”.
- Przywrócenie pełnego backupu lub snapshotu sprzed `selections.json` odtwarza zapisane w nim przypisania zamiast zachowywać obecne.
- Zapis biblioteki odmawia, jeśli plik zmienił się od odczytu — w innym oknie, operacji albo w równolegle uruchomionym `agentbox`. Wcześniej późniejszy zapis mógł po cichu usunąć wcześniejszy.
- Globalna synchronizacja skilli cofa klientów zapisanych wcześniej, gdy kolejny klient odmówi zapisu.
- Import MCP odrzuca niepoprawne typy pól ze wskazaniem ścieżki JSON zamiast zapisywać puste ustawienia; wartość logiczna w `env` jest zapisywana jako `true`/`false`, a nie `1`. Wynik ponownego importu wskazuje identyfikatory faktycznie zapisanych serwerów.
- Limit czasu procesów zewnętrznych obejmuje cały czas życia procesu, także po zamknięciu jego strumieni wyjścia.
- `agentbox sync global --dry-run` niczego nie zapisuje, a `sync global` z `--skills`/`--tags` zachowuje wykluczenia z aplikacji.
- `agentbox mcp assign` z nieznaną nazwą serwera odrzuca polecenie zamiast czyścić przypisanie.
- `agentbox sync all` i `agentbox refresh` kończą się kodem 1, gdy któryś projekt został cofnięty lub pominięty.
- Formularz i widok JSON serwera MCP edytują jeden szkic — przełączanie nie gubi niezapisanych zmian. Błąd wczytania zmiennych i nagłówków blokuje zapis formularza zamiast usuwać je przy zapisie.
- Arkusze `Domyślne dla nowych projektów`, `Skille we wszystkich sesjach`, `Synchronizuj wszystko` i `Przejmij z projektu` zamykają się tylko po udanej operacji; błąd zostaje w arkuszu. `Zapisz i synchronizuj` nie synchronizuje starego wyboru po nieudanym zapisie.
- Podgląd skilli globalnych odpowiada bieżącym zaznaczeniom, a pusty wybór można zsynchronizować, żeby usunąć wcześniej zarządzane skille.
- `Wspólne ustawienia…` folderu nadrzędnego pokazuje zmiany narzędzi, dokumentów, pluginów i wyłączeń globalnych MCP, przenosi wybór pluginów i wymaga jawnej decyzji przy różnych dokumentach. Folder przejmuje wyłączenia globalnych serwerów wspólne dla przechodzących projektów.
- Potwierdzenia usunięcia pokazują „nie udało się ustalić”, gdy nie można sprawdzić użycia, zamiast sugerować, że element jest nieużywany.
- `Dodaj serwer → AI` ma przycisk `Usuń zapamiętany klucz`; dotychczas opisany sposób usunięcia klucza był niedostępny.
- Dialog przywracania snapshotu mówi prawdę o `mcp.json`: przywracane są też zapisane w nim lokalne wartości MCP, w tym tokeny.

## [0.27.0] - 2026-09-13

### Dodano

- `Dodaj serwer → AI` pamięta klucz API OpenAI w pęku kluczy macOS, a nazwę modelu w ustawieniach aplikacji. Kolejne dodanie serwera zaczyna się od wypełnionego formularza zamiast przepisywania klucza. Wyczyszczenie pola klucza i uruchomienie AI usuwa wpis z pęku kluczy; klucz nie trafia do biblioteki ani do kopii zapasowych.

### Naprawiono

- Synchronizacja pojedynczego projektu pokazuje postęp i potwierdzenie. Arkusz podglądu zasłaniał wskaźnik pracy z okna, więc zapis wyglądał na bezczynność, a komunikat o powodzeniu widać było dopiero po zamknięciu arkusza. Arkusz rysuje teraz własny wskaźnik i zamyka się po udanej synchronizacji; błąd zostawia go otwartym z powodem. Ten sam wskaźnik dostał arkusz serwerów globalnych, gdzie przyciski `Synchronizuj` miały ten sam problem.

## [0.26.1] - 2026-09-11

### Zmieniono

- `Sprawdź aktualizacje` i `agentbox update --all` pytają najpierw `git ls-remote` o głowę repozytorium i pomijają te, które odpowiadają zapisanym rewizjom. Przy wielu repozytoriach sprawdzanie nie klonuje już całej biblioteki. Wskazany skill nadal jest pobierany i porównywany bajt po bajcie.
- Przyjęcie aktualizacji bez synchronizacji zapisuje jeden wpis w historii operacji zamiast dwóch. Przy pełnym odświeżeniu aktualizacja ma osobny wpis przed synchronizacją, żeby jej błąd nie ukrył zmiany biblioteki.

## [0.26.0] - 2026-09-11

Wydanie skupione na wyjaśnianiu i kontroli: projekt tłumaczy pochodzenie swojej konfiguracji, a aktualizacje skilli pokazują faktyczne zmiany przed zapisem.

### Dodano

- Szczegóły konfiguracji projektu z pochodzeniem przypisań, tagami, wykluczeniami, stanem plików, różnicami skilli oraz przejściem do definicji, ustawień źródłowych i przejmowania zmian. W CLI: `project explain <nazwa>`.
- Podgląd aktualizacji skilli z wyborem wersji do przyjęcia i zmianami całych katalogów, w tym zasobów binarnych, dowiązań i uprawnień. Zatwierdzenie zapisuje dokładnie obejrzane pliki; zmieniona od podglądu biblioteka blokuje zapis. CLI udostępnia `update <skill|--all> --dry-run`.

### Zmieniono

- Aktualizacje porównują zawartość skilla zamiast oznaczać wszystkie skille z repozytorium po każdym commicie. Pełny backup powstaje przed aktualizacją, a błąd zapisu cofa wszystkie wybrane katalogi. GUI `Odśwież bibliotekę i zsynchronizuj projekty` wymaga zatwierdzenia podglądu.
- Automatyczny backup zapisuje sukcesy i błędy w historii operacji; ustawienia pokazują ostatnią udaną kopię oraz błąd automatyzacji bez przerywania pracy oknem ani toastem.

### Naprawiono

- Potwierdzenie usuwania projektu i instrukcja nie obiecują już przywrócenia tymczasowej kopii z listy odzyskiwania. Wyjaśniają jej rolę przy błędzie oraz odtwarzanie plików przez ponowną konfigurację i synchronizację.

## [0.25.0] - 2026-09-10

Wydanie po trzech rundach zewnętrznego przeglądu kodu. Każdy punkt miał reprodukcję przed poprawką i ma test regresyjny po niej.

### Domknięcie migracji i odzyskiwania

- Wyczyszczone przypisania MCP i dokumentów nie wracają ze starego formatu po ponownym odczycie; edycja definicji utrwala odzyskane przypisania w tej samej transakcji.
- Przywracanie snapshotów stosuje wspólny zapis chroniący `mcp.json` od pierwszego bajtu (0600), także po utracie pliku.
- Uszkodzony plik biblioteki jest nazwany w komunikacie razem z podpowiedzią, gdzie go przywrócić. Odczyt konfiguracji obejmuje teraz również `mcp.json` i `docs.json`, więc surowy błąd parsera bez nazwy pliku pojawiałby się przy zwykłym otwarciu listy projektów.
- Zapis metadanych, przywracanie snapshotów i instalacja pluginów zachowują prywatną kopię dyskową oraz zgłaszają oba błędy, jeśli rollback zawiedzie. Nieczytelny oryginał zatrzymuje operację przed zapisem.

Poprawki z zewnętrznego przeglądu kodu. Każdy punkt miał reprodukcję przed poprawką i ma test regresyjny po niej.

### Bezpieczeństwo

- **Synchronizacja mogła usunąć pliki poza projektem przez dowiązanie symboliczne.** Sprawdzanie nazwy wpisu w manifeście nie wystarcza, jeśli sam `.claude/skills` jest linkiem prowadzącym gdzie indziej — zwykły wpis `demo` trafiał wtedy poza projekt. Katalog docelowy jest teraz weryfikowany po rozwiązaniu dowiązań, po obu stronach porównania. Nie dotyczy `~/.claude/skills` i jego odpowiedników: podlinkowanie ich do repozytorium z dotfiles to normalna praktyka, a tam nie ma projektu, z którego można by wyjść.

- **Manifest skilli mógł wskazać katalog poza katalogiem skilli.** Identyfikatory z `.skillbox.json` były doklejane do ścieżki i przekazywane do usuwania bez sprawdzenia, a plik ten leży w `.claude/skills/`, czyli jedzie razem z repozytorium. Wpis w rodzaju `../../victim` w sklonowanym projekcie kasował katalog niemający ze skillami nic wspólnego — przy zwykłej synchronizacji, nie tylko przy sprzątaniu. Identyfikator musi być teraz nazwą jednego katalogu, a manifest z takim wpisem blokuje projekt zamiast po cichu pomijać wpis.
- **`mcp.json` mógł zawierać token przy domyślnych uprawnieniach.** Od 0.18.0 wartości lokalne trafiają wprost do tego pliku, ale nie objęła go ochrona, którą miał wcześniejszy `mcp-secrets.json`. Plik, katalog snapshotów, kopie w snapshotach i w pełnych backupach dostają teraz 0600/0700.

### Naprawiono

- **Biblioteka sprzed 0.17.0 traciła wszystkie przypisania**, bo `tools`, `skillIDs` i `tagi` przestały być czytane z `projects.local.json`, a `selections.json` jeszcze nie istniał. Pierwsza synchronizacja traktowała wtedy skille zainstalowane w projektach jako przeznaczone do usunięcia i kasowała je. Stary format jest teraz wczytywany i uzupełniany także wtedy, gdy `selections.json` jest niepełny.
- **Nieczytelny, niezarządzany `AGENTS.md` był kasowany.** Plik, którego nie dało się odczytać jako UTF-8, stawał się w podglądzie pustą treścią, a pusta treść znaczy „usuń". Plik, którego Agentbox nie zarządza i nie potrafi odczytać, zostaje teraz nietknięty.
- **Nieudane usunięcie skilla zostawiało bibliotekę w stanie niespójnym** — pliki znikały, zanim odczytana została konfiguracja projektów, więc błąd zostawiał katalog wymieniający skill, którego już nie ma. Usunięcie jest jedną transakcją: katalogi wracają na miejsce, jeśli zapis metadanych się nie powiedzie.
- **Wykluczenie z Gita w worktree trafiało do pliku, którego Git nie czyta.** `info/exclude` jest jeden na repozytorium i leży we wspólnym katalogu; poprzednia poprawka szła za `gitdir:` i zapisywała wykluczenia do `.git/worktrees/<nazwa>/info/exclude`. Teraz podążamy za `commondir`, tak jak robi to sam Git, a test sprawdza wynik przez `git check-ignore` zamiast pytać o zdanie tę samą funkcję, którą testuje.
- **Backup starej biblioteki gubił odzyskane przypisania.** Kopia zapisywała surowy `selections.json` obok przekodowanego `projects.local.json`, więc backup biblioteki sprzed 0.17 nie zawierał ani starych pól, ani odzyskanych selekcji — przywrócenie dawało pustą bibliotekę. Obie połowy pochodzą teraz z jednego, już zmigrowanego odczytu.
- **Migracja obejmowała tylko skille.** Dawny format trzymał też przypisania serwerów MCP (`projectServerIDs`/`projectServerTags`), dokumentów (`projectDocIDs`/`projectDocTags`) i wybór globalny (`globalTools`/`globalSkillIDs`/`globalTags`). Wszystkie są teraz odzyskiwane, scalane pole po polu, więc biblioteka zmigrowana w połowie też wychodzi kompletna.
- **Przywrócenie starego backupu cofało ochronę uprawnień** — kopiowany `mcp.json` przynosił ze sobą uprawnienia z archiwum. Ochrona jest nakładana po restore z aktualnej reguły.
- **Nieudane cofanie zmian było ukrywane.** `try?` połykało błąd rollbacku, a `defer` kasował kopię ratunkową — użytkownik dostawał komunikat o cofnięciu operacji nad projektem w stanie pośrednim. Teraz zgłaszane są oba błędy, a kopia zostaje zachowana i wskazana w komunikacie.
- **Wykluczenie generowanych plików z Gita pomijało worktree i submoduły**, gdzie `.git` jest plikiem, a nie katalogiem. Lokalizacja `info/exclude` jest ustalana z `gitdir:`, a niemożność jej ustalenia jest błędem, nie cichym pominięciem.
- **Wyłączenie globalnego serwera MCP dla Claude mogło nie zostać zapisane.** Porównanie „czy projekt jest aktualny" pomijało plik z wyłączeniami, więc synchronizacja kończyła się sukcesem bez zapisu, a stan projektu pokazywał `Aktualny`.
- **Edytor JSON gubił sekrety starszych serwerów** — eksport pokazywał `""` zamiast wartości z `mcp-secrets.json`, a zapis takiego JSON-a nadpisywał działającą konfigurację pustką.
- **Zapis całej konfiguracji MCP kasował tagi i włączał wyłączone serwery**, bo format `mcpServers` nie ma na nie miejsca. Import zachowuje teraz to, czego edytowany format nie potrafi wyrazić.
- **Synchronizacja globalna nie sprzątała po odznaczonym kliencie** i pomijała wykluczenia skilli, mimo że interfejs pozwala je ustawić.
- **Usunięcie folderu nadrzędnego gubiło jego wyłączenia globalnych serwerów MCP**, więc projekty zaczynały je z powrotem dziedziczyć jako aktywne.
- **Nieczytelnego pliku użytkownika nie wolno nadpisać — również poza dokumentami.** Ta sama pomyłka miała jeszcze trzy siedliska: `.gitignore`, `.codex/config.toml` i `.git/info/exclude` były czytane „miękko", a nieodczytany plik stawał się pustym tekstem, po czym Agentbox dopisywał do niego swoje i zapisywał całość — kasując treść, której nie zrozumiał. Wszystkie trzy przechodzą teraz przez jedno `existingText`, które zgłasza błąd zamiast zaczynać od zera.
- **Sprzątanie po odznaczonym kliencie kasowało dowiązanie użytkownika.** `~/.claude/skills` podlinkowany do repozytorium z dotfiles jest normalną konfiguracją; opróżniony katalog jest usuwany tylko wtedy, gdy nie jest dowiązaniem.
- **Podgląd twierdził, że nietykalny dokument zniknie.** Poprawka zatrzymała kasowanie, ale okno i `agentbox docs preview` nadal pisały „plik nie zostanie utworzony". Oba mówią teraz, że plik zostanie bez zmian.
- **Ciche cofanie zmian znikło z całego rdzenia.** Poza synchronizacją ten sam wzorzec siedział jeszcze w zapisie plików MCP, w zapisie dokumentów, w zapisie metadanych biblioteki, w przywracaniu pełnego backupu i w przywracaniu ustawień pluginów Claude Code — pięć miejsc, w których nieudane cofnięcie było przemilczane. Wszystkie siedem korzysta teraz z jednego `RollbackReport`: zgłasza oba błędy i zachowuje kopię, z której cofało.
- **Usuwanie skilla powtarzało ten sam wzorzec**: `try?` wokół przywracania katalogów, a zaraz potem kasowanie kopii ratunkowej. Teraz oba błędy są zgłaszane razem, a kopia zostaje.
- **Formularze zamykały się przed wynikiem zapisu** — projektu, folderu nadrzędnego (także zakładanego z grupy), wsadu projektów, skilla, dokumentu, tagów zbiorczych i importu z Git. Nieudany zapis oznaczał utratę wszystkiego, co użytkownik wpisał. Arkusz zamyka się teraz dopiero po potwierdzonym sukcesie.
- **`Zaktualizuj wszystkie` zapisywało błąd jako sukces** („Zaktualizowano 0 skilli"). Regresja z 0.23.0.
- **Generator TOML nie escapował znaków sterujących**, więc wielowierszowy argument serwera MCP tworzył `config.toml`, którego Codex nie potrafił sparsować.
- `AGENTS.md` i instrukcja opisywały trójstopniową klasyfikację wartości MCP („zmienna, sekret lokalny, wartość zwykła"), która zniknęła z kodu w 0.18.0, oraz heurystykę rozpoznającą sekrety po nazwie klucza, której już nie ma. Oba miejsca mówią teraz, co naprawdę robi kod, a `AGENTS.md` dostał sekcję o obsłudze błędów, bo wspólnym mianownikiem tego przeglądu było niespójne stosowanie zasad, które projekt już miał.

## [0.24.0] - 2026-09-10

### Dodano

- **Pluginy Claude Code w CLI**: `agentbox plugin list | add | assign | remove`. Dotąd `sync` i `refresh` instalowały pluginy, ale zdefiniować je w bibliotece i wybrać dla projektu dało się wyłącznie w oknie aplikacji — skryptowana konfiguracja maszyny zatrzymywała się dokładnie w tym miejscu. `list` pokazuje przy każdej definicji, gdzie jest używana, licząc dziedziczenie z folderu nadrzędnego; `assign` odrzuca projekt, który dziedziczy ustawienia, tak samo jak `mcp assign`; `remove` mówi, kogo dotyczyła definicja, i zostawia w projektach to, co Claude Code już zainstalował.

### Zmieniono

- `docs/CLI.md` nadgania pięć wydań, w których nie było ruszane: doszły dokumenty i pluginy w opisie synchronizacji, wyjaśnienie licznika `~` w `project status`, jeden klon na repozytorium w `update --all`, polecenia `usage` i `project adopt-changes` oraz sekcja o tym, czego CLI nie ma i gdzie tego szukać w aplikacji.

## [0.23.0] - 2026-09-10

### Dodano

- **Przejmowanie zmian z projektu do biblioteki.** Skill poprawiony wprost w folderze projektu — tam, gdzie się pracuje, z otwartym klientem — był dotąd w ślepym zaułku: aplikacja widziała rozjazd, a jedyna oferowana akcja nadpisywała poprawkę wersją z biblioteki. `⋯ → Przejmij z projektu…` pokazuje teraz obie rzeczy naraz: skille, których biblioteka nie zna, i zarządzane skille zmienione w projekcie po ostatniej synchronizacji. Pokazywany jest wyłącznie przypadek jednoznaczny — jeśli kopia w bibliotece też się zmieniła, to zwykła nieaktualność projektu. Dwa projekty, które zmieniły ten sam skill inaczej, zatrzymują operację z nazwami obu, zamiast po cichu wybrać jedną wersję. Skill z Git jest wypisany, ale nieaktywny, bo `Aktualizuj` i tak zastąpiłby kopię biblioteczną zawartością repozytorium. W terminalu: `agentbox project adopt-changes <nazwa> [--yes]`.
- **Różnica przed zapisem.** Podgląd synchronizacji pokazuje `Co się zmieni w pliku`: porównanie linia po linii tego, co leży na dysku, z tym, co Agentbox zapisze — zamiast samego licznika `+3 ~1 -0`. Niezmieniona część długiego pliku jest zwinięta, a plik o już właściwej treści mówi wprost, że nic nie zostanie zapisane. Pełna wynikowa treść jest o jedno kliknięcie dalej, tam gdzie była.
- **„Gdzie tego używam".** Każdy skill w bibliotece pokazuje, do ilu projektów trafia — licząc te, które biorą go przez tag albo przez folder nadrzędny, i pomijając te, które go wykluczają. Potwierdzenia usunięcia skilla, serwera MCP, dokumentu i definicji pluginu powtarzają tę liczbę, więc `Usunąć skill?` nie jest już pytaniem zadanym w ciemno przy bibliotece obsługującej kilkadziesiąt projektów. W terminalu: `agentbox usage <skill>`.

### Naprawiono

- Podgląd synchronizacji ostrzegał, że zapis do `opencode.jsonc` usunie komentarze i formatowanie. Od 0.21.2 to nieprawda — podmieniany jest wyłącznie zarządzany klucz `mcp`.

## [0.22.0] - 2026-09-10

### Dodano

- Agentbox obserwuje folder biblioteki i sam odświeża okno, gdy coś zmieni się poza aplikacją: skill poprawiony w edytorze, `agentbox` uruchomiony w terminalu, przywrócony backup. Dotąd okno pokazywało bibliotekę taką, jaka była w chwili otwarcia, a projekt wymagający synchronizacji ujawniał się dopiero przy najbliższym kliknięciu. Własne zapisy Agentbox (snapshoty i backupy) są pomijane, więc obserwacja nie odpowiada na samą siebie.

### Naprawiono

- `AGENTS.md` i ekran ustawień opisywały nieistniejące repozytorium backupu Git biblioteki — funkcja została usunięta w 0.18.0, a oba miejsca nadal ją obiecywały. Teraz mówią, czym backup naprawdę jest: `backups/full/` i `.agentbox-snapshots/` na tym Macu.

### Zmieniono

- Warstwa okna (`AppModel`, obserwator biblioteki) ma własny zestaw testów — kolejność akcji i przeładowania, treść komunikatów, wpisy w dzienniku operacji i reguły obserwatora. Dotąd testy pokrywały wyłącznie rdzeń, a `AppModel` był jedyną nieprzetestowaną warstwą, którą użytkownik widzi bezpośrednio.

## [0.21.2] - 2026-09-10

### Naprawiono

- Zmiana serwera MCP, dokumentu albo skilla nie odznaczała projektów jako wymagających synchronizacji. Stan projektu liczył wyłącznie *nazwy*: identyfikator skilla, nazwę serwera, identyfikator dokumentu. Poprawiona komenda serwera, przepisana treść dokumentu i skill zmieniony wprost w folderze biblioteki nie zmieniają żadnej nazwy, więc projekt dalej pokazywał `Aktualny`, choć jego pliki były nieaktualne. Stan porównuje teraz również zawartość plików — dokładnie tak, jak robi to sama synchronizacja przy decyzji o zapisie.
- Synchronizacja wszystkich projektów prosiła Claude Code o instalację każdego wybranego pluginu w każdym projekcie, przy każdym uruchomieniu — także wtedy, gdy plugin był już zainstalowany. Jedno wywołanie CLI trwa około 3,5 s, więc biblioteka z 53 projektami i trzema pluginami spędzała na tym kilka minut za każdym razem. Agentbox sprawdza teraz `settings.json` projektu (tę samą odpowiedź pokazuje podgląd) i uruchamia CLI tylko dla pluginu, którego naprawdę brakuje.
- Zapis serwerów MCP do `opencode.jsonc` kasował wszystkie komentarze użytkownika i przestawiał kolejność kluczy, bo cały plik był serializowany od nowa. Teraz podmieniany jest wyłącznie zarządzany klucz `mcp`, a reszta pliku zostaje bajt w bajt.
- Nieudana instalacja pluginu (na przykład przy chwilowym braku sieci) cofała poprawnie zapisane już skille, MCP i dokumenty tego projektu i zatrzymywała cały przebieg. Pluginy instalują się teraz przed zapisem plików: nieudana instalacja zostawia pliki projektu nietknięte.
- `Odśwież bibliotekę` i `agentbox update --all` klonowały repozytorium raz na skill, a nie raz na repozytorium — 40 skilli z 8 repozytoriów oznaczało 40 klonów — i zapisywały katalog po każdym skillu, przez co jedna aktualizacja zużywała całą dziesięcioelementową historię snapshotów. Aktualizacja jest teraz jedną operacją: jeden klon na repozytorium i jeden zapis. Repozytorium, do którego nie da się dotrzeć, przerywa tylko swoje skille.
- Aplikacja uruchomiona z Findera nie znajdowała Claude Code zainstalowanego w `~/.claude/local` ani `~/.local/bin`, bo dziedziczy z Findera okrojony `PATH`. Te lokalizacje są teraz sprawdzane wprost.

### Zmieniono

- Synchronizacja wszystkich projektów liczy podgląd każdego projektu raz, zamiast trzech razy, i raz porównuje pliki z biblioteką zamiast dwóch razy. Kolejność zapisu, transakcyjność i zawartość plików wynikowych nie zmieniają się ani o bajt.

## [0.21.1] - 2026-09-09

### Naprawiono

- Pasek postępu synchronizacji wszystkich projektów był rysowany w oknie głównym, więc arkusz `Synchronizacja wszystkich projektów` całkowicie go zasłaniał — licznik `4/45` pojawiał się dopiero po zamknięciu okna. Arkusz pokazuje teraz ten sam pasek u siebie, w trakcie trwania operacji. Sama synchronizacja nie zmienia się ani o krok.

## [0.21.0] - 2026-09-08

### Dodano

- Synchronizacja wszystkich projektów, `Odśwież bibliotekę i zsynchronizuj projekty` oraz `Sprawdź stan` pokazują postęp zamiast samego kręcącego się wskaźnika: pasek, licznik `3/30` i nazwa projektu, którym operacja akurat się zajmuje. Licznik rozróżnia fazę liczenia planu (`Sprawdzam <projekt>`) od zapisu (`Synchronizuję <projekt>`), a `Sprawdź stan` pokazuje swój licznik obok listy projektów, bez przesłaniania okna. Sama synchronizacja, kolejność zapisu i transakcyjność nie zmieniają się ani o krok.

## [0.20.3] - 2026-09-01

### Naprawiono

- Serwer MCP z wartościami zapisanymi przez starszą wersję w `mcp-secrets.json` otwierał się w edytorze bez żadnych pól, a zapis kasował nagłówek lub zmienną, którą taka wartość obsługiwała — bez ostrzeżenia. Edytor pokazuje je teraz jak każdą inną wartość lokalną, a zapis przenosi je do `mcp.json`. Treść wynikowych plików projektu nie zmienia się ani o bajt.

## [0.20.2] - 2026-09-01

### Naprawiono

- Sekcja `Pluginy Claude` była dostępna tylko w edytorze pojedynczego projektu i w ustawieniach istniejącego folderu nadrzędnego. Brakowało jej w `Domyślne dla nowych projektów`, w `Dodaj wiele` oraz przy zakładaniu folderu nadrzędnego z istniejących projektów — mimo że wszystkie trzy zapisują wybór, który synchronizacja i tak czyta. Edytor globalny („Skille we wszystkich sesjach") świadomie nie pokazuje pluginów: Claude Code instaluje je w folderze projektu, którego ten cel nie ma.
- Błąd polecenia zewnętrznego nie ujawnia już hasła ani tokenu z adresu repozytorium. Git powtarza w komunikacie remote, na którym się wywrócił, a ten trafiał w całości do historii operacji; teraz `https://user:token@host` jest maskowany do `https://user:***@host`. Adresy bez poświadczeń, w tym `git@host:ścieżka`, pozostają czytelne.
- Nieudane przywracanie snapshotu biblioteki cofa się w całości: pliki, których biblioteka wcześniej nie miała, są usuwane zamiast zostawać jako jedyny ślad po nieudanej operacji. Zapis idzie teraz w ustalonej kolejności, więc przerwane przywracanie zostawia za każdym razem ten sam stan, a nie losowy.

## [0.20.1] - 2026-09-01

### Naprawiono

- Snapshot biblioteki nie zawierał `selections.json`, więc przywrócenie snapshotu odtwarzało katalog skilli, ale zostawiało przypisania (skille, serwery MCP, dokumenty, pluginy i narzędzia) w stanie sprzed przywracania. Snapshot obejmuje teraz ten plik, a lista plików snapshotu przestała obiecywać coś, czego w nim nie było. Starsze snapshoty, powstałe bez tego pliku, wciąż przywracają się poprawnie.
- Nieudana synchronizacja projektu nie cofała zmian w `.claude/settings.local.json`. Jeśli zapis MCP się powiódł, a późniejszy etap (dokumenty lub pluginy) zawiódł, `mcp-manifest.json` wracał do poprzedniego stanu, ale wyłączenie globalnego serwera Claude Code zostawało w projekcie — i przy kolejnej synchronizacji nie było już rozpoznawane jako zarządzane przez Agentbox. To samo dotyczyło `Usuń i posprzątaj pliki`.

### Usunięto

- Pozostałości po wycofanym backupie Git biblioteki: commit i push biblioteki, przywracanie ze zdalnego repozytorium, status backupu Git oraz generowanie `.gitignore` biblioteki. Nic z tego nie było już dostępne z aplikacji ani z CLI. Import i aktualizacja skilli z Git działają bez zmian.
- Pole `backupRemote` w `projects.local.json` — przechowywało adres zdalnego repozytorium dla usuniętego backupu. Starsze pliki nadal wczytują się poprawnie; pole jest pomijane przy najbliższym zapisie.
- Nieużywane wykrywanie sekretów przy imporcie MCP oraz zapis `mcp-secrets.json`. Odczyt starego pliku pozostaje, więc biblioteki z wcześniejszymi wartościami sekretów działają dalej.

## [0.20.0] - 2026-08-31

### Dodano

- `Biblioteka → Pluginy` pozwala poprawić (`Edytuj`) i usunąć definicję pluginu. Poprawka obowiązuje wszystkie projekty, które mają ją zaznaczoną; usunięcie kasuje też wybór we wszystkich projektach, a pluginów zainstalowanych już przez Claude Code nie rusza.
- Sekcja `Pluginy Claude` jest widoczna także w edytorze pojedynczego projektu, nie tylko w ustawieniach folderu nadrzędnego.
- Podgląd synchronizacji rozróżnia pluginy `Już w projekcie` od tych, które zostaną zainstalowane, i pokazuje ich identyfikator oraz zakres.

### Naprawiono

- Zapis wyboru pluginów dla projektu korzystającego z ustawień folderu nadrzędnego zmieniał po cichu wszystkie projekty w tym folderze. Teraz jest odrzucany tak samo jak przy skillach i MCP, a panel projektu wyszarza listę i mówi, skąd wybór pochodzi.
- Usunięcie pluginu z projektu odznacza go też w wyborze z biblioteki, więc kolejna synchronizacja go nie przywraca.
- Projekt z zaznaczonym, jeszcze niezainstalowanym pluginem nie jest już oznaczany jako zsynchronizowany — plakietka i podsumowanie `Synchronizuj wszystko` liczą brakujące pluginy.
- Instalacja pluginu przekazuje `--yes`, więc plugin instalowany komendą zadeklarowaną w marketplace nie przerywa synchronizacji z powodu braku terminala.
- Nieudana instalacja pluginu przywraca `.claude/settings.json` i `.claude/settings.local.json` sprzed synchronizacji, więc projekt nie zostaje z połową wybranych pluginów po wycofanej zmianie.
- Wpis w `enabledPlugins` zapisany inaczej niż `true`/`false` — obiektem z konfiguracją albo tekstem — jest odczytywany zamiast po cichu pomijany.
- Definicja pluginu jest przycinana z białych znaków i sprawdzana przy zapisie: pusty identyfikator oraz zduplikowana nazwa są odrzucane z czytelnym komunikatem.

## [0.19.3] - 2026-08-31

### Naprawiono

- Podglądy pojedynczej i zbiorczej synchronizacji pokazują pluginy Claude oraz informują, że będą sprawdzone lub zainstalowane.

## [0.19.2] - 2026-08-31

### Naprawiono

- Instalacja pluginów z aplikacji poprawnie znajduje Claude Code z Homebrew (`/opt/homebrew/bin/claude`), także gdy aplikacja GUI nie dziedziczy PATH Terminala.

## [0.19.1] - 2026-08-31

### Naprawiono

- Pluginy Claude są widoczne także w ustawieniach folderu nadrzędnego i dziedziczone przez jego projekty.

## [0.19.0] - 2026-08-31

### Dodano

- `Biblioteka → Pluginy` przechowuje definicje marketplace’ów i pluginów Claude Code. Można je zaznaczać dla projektu, a `Synchronizuj` instaluje wybrane pluginy przez Claude Code w zakresie projektu albo lokalnego Maca.

## [0.18.9] - 2026-08-31

### Dodano

- Projekty mają teraz panel `Pluginy Claude`, który instaluje pluginy Claude Code z marketplace’u w zakresie współdzielonego projektu albo tylko lokalnego Maca oraz pokazuje i usuwa aktywne pluginy.

## [0.18.8] - 2026-08-31

### Dodano

- Zaznaczoną grupę skilli można teraz usunąć zbiorczo z paska akcji. Operacja wymaga potwierdzenia, usuwa też przypisania projektów i zapisuje całość jako jedną zmianę biblioteki.

## [0.18.7] - 2026-08-31

### Naprawiono

- Duplikowanie serwera MCP zapisuje teraz pełną kopię 1:1, również URL, zmienne, nagłówki i wartości lokalne. Nazwę nowej kopii wybiera użytkownik w osobnym oknie.

## [0.18.6] - 2026-08-31

### Dodano

- Menu serwera MCP ma akcję `Duplikuj…`, która otwiera niezapisaną kopię kompletnej konfiguracji z nową nazwą. Można od razu podmienić URL, na przykład na adres przez Tailscale; przypisania projektów nie są kopiowane.

## [0.18.5] - 2026-08-30

### Naprawiono

- Import i ręczna edycja JSON-a MCP akceptują teraz typograficzne cudzysłowy wstawiane przez macOS. Poprawny JSON pozostaje bez zmian; normalizacja jest podejmowana wyłącznie jako drugi krok po nieudanym odczycie.

## [0.18.4] - 2026-08-29

### Dodano

- `Domyślne dla nowych projektów` jest teraz prawdziwym, lokalnym szablonem skilli, MCP i dokumentów. `Dodaj projekt` oraz `Dodaj wiele` używają go jako edytowalnego punktu startowego, bez zmiany istniejących projektów.

### Zmieniono

- Skille synchronizowane we wszystkich sesjach są oddzielną akcją `Projekty → Więcej → Skille we wszystkich sesjach…`, zamiast błędnie nazwanych domyślnych projektów.

## [0.18.3] - 2026-08-29

### Zmieniono

- Interfejs ma teraz trzy główne obszary: `Biblioteka`, `Projekty` i `Ustawienia`. Backup oraz odzyskiwanie są w `Ustawienia → Backup i odzyskiwanie`, a historia operacji w menu `Narzędzia`.
- Widok Projektów otrzymał układ tabelaryczny z wyraźnymi kolumnami projektu, stanu, zawartości i akcji. Domyślne ustawienia dla nowych projektów są oddzielone od listy projektów.
- Dodawanie elementów biblioteki jest zebrane w pojedynczych przyciskach z menu, aby akcje importu nie konkurowały ze sobą na pasku narzędzi.
- Dodawanie serwera MCP otwiera jeden ekran z zakładkami `Kreator`, `JSON` i `AI`. Edycja całej konfiguracji jest bezpośrednim przyciskiem, bez menu z jedną opcją.
- Zakładka skilli ma jednoznaczną akcję `Sprawdź aktualizacje`; pełny workflow z backupem i synchronizacją projektów przeniósł się do menu `Narzędzia`.

## [0.18.2] - 2026-08-29

### Naprawiono

- Nowe pełne backupy nie tworzą już pustego `mcp-secrets.json`. Wartości MCP są w `mcp.json`; kopie ze starszego formatu zachowują swój plik sekretów, aby nadal dało się je bezpiecznie odtworzyć.

### Zmieniono

- Instrukcja obsługi opisuje wyłącznie lokalny backup i obecny, prosty model wartości MCP.

## [0.18.1] - 2026-08-29

### Zmieniono

- Akcja `Odśwież wszystko` jest w `Biblioteka`, gdzie rozpoczyna się praca z aktualizacjami skilli; sekcja Backup pozostaje miejscem zarządzania kopiami.

## [0.18.0] - 2026-08-29

### Dodano

- Biblioteka skilli pokazuje po sprawdzeniu aktualizacji przycisk `Aktualizuj <liczba>`, który pobiera wszystkie wykryte rewizje Git. Nieudane repozytorium nie zatrzymuje aktualizacji pozostałych skilli, a wynik jest zapisany w historii operacji.
- `Backup → Odśwież wszystko` jest GUI-owym odpowiednikiem `agentbox refresh`: aktualizuje skille, tworzy pełny backup lokalny, a następnie transakcyjnie synchronizuje wszystkie projekty.
- MCP ma jeden prosty model wartości: `${NAZWA}` oznacza zmienną systemową, a wszystkie pozostałe wartości — także hasła i tokeny — są przechowywane jawnie lokalnie w `mcp.json` i pełnym backupie lokalnym.

### Usunięto

- Backup Git oraz zdalne odtwarzanie biblioteki z interfejsu i CLI. `agentbox refresh` używa wyłącznie pełnego backupu lokalnego.

## [0.17.1] - 2026-08-29

### Naprawiono

- `MCP → Importuj z JSON` rozpoznaje teraz pojedynczą definicję serwera (np. `uvx` z `args` i `env`) zamiast błędnie traktować `env` jak mapę serwerów. Importer proponuje nazwę serwera z argumentów, a użytkownik może ją podać samodzielnie.

### Dodano

- Kreator `MCP → Importuj z JSON → Przygotuj z AI`: z instrukcji instalacji lub README tworzy kandydacki JSON przez OpenAI. Klucz API nie jest zapisywany, a wynik zawsze trafia najpierw do analizy, wyboru serwerów i kontroli klasyfikacji sekretów.

## [0.17.0] - 2026-08-28

### Zmieniono

- Pasek boczny ma cztery pozycje zamiast ośmiu: `Biblioteka`, `Projekty`, `Backup`, `Ustawienia`. Żadna funkcja nie została usunięta — zmieniła się oś podziału. Aplikacja była pocięta według *typu rzeczy*, a używa się jej według *miejsca, w które ta rzecz ma trafić*.
- `Skille`, `MCP` i `Dokumenty` to teraz jedna `Biblioteka` z przełącznikiem typu. Wyszukiwanie i filtr tagów są wspólne i nie resetują się przy zmianie typu — serwery MCP i dokumenty zyskały przy okazji wyszukiwanie i filtrowanie po tagu, których wcześniej miały tylko skille. Panele szczegółów zostały osobne dla każdego typu, bo podgląd `SKILL.md`, formularz serwera i edytor dokumentu to realnie różne rzeczy.
- `Globalne` przestało być osobną zakładką. Ten Mac jest teraz pierwszym wierszem listy w `Projekty` (`Wszystkie sesje`) i otwiera ten sam edytor co projekt — bo globalne skille to miejsce, w które coś trafia, a nie inny rodzaj ekranu.
- `MCP globalne` nazywa się `Serwery klientów` i otwiera się jako arkusz z `Projekty`. Stara nazwa zderzała się z `Globalne`, a znaczyła coś przeciwnego: `Globalne` wypycha twoje skille do `~/.claude/skills`, a ta lista tylko wyłącza serwery zadeklarowane przez kogoś innego. Sama macierz serwer × projekt działa bez zmian.
- Przycisk `Synchronizuj wszystkie projekty` zniknął z `Serwerów klientów` — ta sama akcja była już w `Projekty` i tam jest jej miejsce.

### Format biblioteki

- **Nowy plik `selections.json`.** Wszystko, co jest do czegoś przypięte — narzędzia, skille, tagi skilli, wykluczenia, serwery MCP, tagi MCP, dokument i tagi dokumentów — leży teraz w jednym pliku, pod jednym kluczem na miejsce: id projektu, id folderu nadrzędnego albo `global`. Wcześniej było to rozrzucone po trzech plikach w trzech różnych kształtach.
- `projects.local.json` trzyma już tylko tożsamość projektu: `id`, `name`, `path`, `manageGitignore`, `rootID`, `overridesRoot`. Zniknęły z niego `tools`, `skillIDs`, `tags`, `excludedSkillIDs` oraz `globalTools`/`globalSkillIDs`/`globalTags`.
- `mcp.json` stracił `projectServerIDs` i `projectServerTags`, `docs.json` — `projectDocIDs` i `projectDocTags`. Oba trzymają już wyłącznie definicje: serwery i dokumenty.
- **`selections.json` jest częścią backupu Git**, w odróżnieniu od `projects.local.json`. Klucze to same UUID-y, a wartości nazywają skille, serwery i dokumenty, które i tak leżą w bibliotece — nie ma tam ścieżek ani nazw projektów. Efekt uboczny na plus: `restore` odtwarza teraz także przypisania skilli, czego stary układ potrafił tylko dla serwerów i dokumentów.
- Usunięta martwa migracja presetów MCP z 0.3.1 — zapisywała pole, którego nic już nie czyta.

### Wewnętrznie

- Jeden typ `AttachmentSelection` opisuje wszystko, co trafia w jedno miejsce, a `SelectionTarget` mówi, o które miejsce chodzi: projekt, folder nadrzędny albo ten Mac. Jedno `selection(for:)` odpowiada na pytanie „co tu jest przypięte", zamiast sześciu akcesorów, z których każdy sam odtwarzał regułę dziedziczenia.
- `LocalConfiguration.resolved(_:)` jest jedynym szwem, w którym `selections.json` wraca do kształtu czytanego przez całą ścieżkę synchronizacji — dzięki temu przeniesienie danych do osobnego pliku nie dotknęło `ProjectSync`, `MCPService` ani `DocsService` poza odczytem przypisań.
- Cztery edytory (projekt, folder nadrzędny, `Dodaj wiele`, zakładanie folderu z istniejących projektów) powtarzały ten sam zestaw ośmiu pól stanu. Wszystkie korzystają teraz ze wspólnego `AttachmentPicker`.
- `mcpSelectionID(for:)` i `docSelectionID(for:)` były dwiema identycznymi funkcjami o różnych nazwach — zostało jedno `selectionID(for:)`.
- Testy rozbite z jednego pliku na 2264 linie na dziewięć plików tematycznych.

## [0.16.1] - 2026-08-28

### Naprawiono

- Okna edytorów (projekt, folder nadrzędny, `Dodaj wiele`, wspólne ustawienia grupy, serwer MCP) miały sztywną wysokość 760–900 pt, większą niż okno aplikacji. Na laptopie dolna część arkusza — razem z przyciskiem `Zapisz` — lądowała pod Dockiem i nie dało się jej kliknąć. Wysokość każdego arkusza jest teraz liczona z faktycznej wysokości aktywnego ekranu (bez paska menu i Docka), więc ten sam edytor jest przestronny na monitorze zewnętrznym i po prostu przewijalny na laptopie.
- `Anuluj` i `Zapisz` w długich edytorach jechały razem z przewijaną treścią. Są teraz zapięte na dole arkusza i widoczne niezależnie od tego, jak daleko przewinięto formularz.

## [0.16.0] - 2026-08-28

### Dodano

- `MCP globalne`: opcja `Wyłączaj w nowych projektach i folderach` przy każdym serwerze. Wyłączanie globalnego serwera jest z natury per projekt, więc bez tego projekt dodany za miesiąc znów widziałby go jako aktywny i trzeba by pamiętać o ponownym kliknięciu `Wyłącz wszędzie`. Opcja obowiązuje wyłącznie przy tworzeniu nowego projektu albo folderu — istniejące pozycje nie są nią ruszane, więc można ją włączać i wyłączać bez skutków ubocznych. CLI: `agentbox mcp global defaults [add|remove <tool> <serwer>]`.

## [0.15.2] - 2026-08-28

### Dodano

- CLI: `agentbox mcp global list|disable|enable <folder> --folder` adresuje folder ze wspólnymi ustawieniami zamiast pojedynczego projektu. Dotąd projekt dziedziczący ustawienia z folderu był odrzucany, a komendy na sam folder nie było — jedyną drogą pozostawało GUI.

### Zmieniono

- Odmowa dla projektu dziedziczącego podaje teraz nazwę folderu i gotową komendę z `--folder` zamiast ogólnej wskazówki.
- `.claude/settings.local.json` trafia do `.git/info/exclude` dopiero wtedy, gdy Agentbox faktycznie zapisze w nim wyłączenie globalnego serwera, i pod własnym nagłówkiem — nie razem z plikami MCP pod nagłówkiem ostrzegającym o sekretach, których ten plik nie zawiera.

## [0.15.1] - 2026-08-28

### Naprawiono

- Synchronizacja projektu z zaznaczonym Claude Code przepisywała `.claude/settings.local.json` nawet wtedy, gdy Agentbox nie zarządzał w nim żadnym wpisem — klucze lądowały posortowane alfabetycznie, ze zmienionym formatowaniem. To plik użytkownika, w którym Claude Code zapisuje własne decyzje o uprawnieniach, więc jest teraz zwracany bajt w bajt, dopóki Agentbox faktycznie czegoś w nim nie zarządza — dokładnie ta sama zasada, którą stosuje `.mcp.json`. Plik zawierający tylko `{}` nie jest już z tego powodu usuwany.
- Odznaczenie narzędzia w projekcie nie sprzątało jego wyłączeń globalnych serwerów: `enabled = false` zostawało w `.codex/config.toml`, a nazwa w `disabledMcpServers`, mimo że edytor projektu nie miał już jak ich pokazać. Teraz znikają razem z resztą plików narzędzia.
- `MCP globalne`: rozwinięty serwer pokazywał projekty folderu wyłącznie z listy tego folderu, więc projekt leżący fizycznie w tym samym katalogu, ale dodany osobno, w ogóle nie pojawiał się na liście — mimo że liczył się do plakietki. Lista jest teraz budowana z projektów, nie z folderów, więc pokazuje każdy projekt dokładnie raz.
- `MCP globalne`: projekt z własnymi ustawieniami, który nie ma zaznaczonego danego narzędzia, dostawał dla niego checkbox (np. Codex w projekcie bez Codexa). Wiersze są teraz filtrowane po narzędziu.
- `MCP globalne`: plakietka `wyłączony w N/M` liczyła folder jako jedną pozycję, więc mianownik nie zgadzał się z liczbą widocznych checkboxów. Teraz liczy projekty.
- `MCP globalne`: pytanie o nadanie projektowi własnych ustawień podstawiało jego nazwę w miejsce nazwy folderu, z którego dziedziczy.

## [0.15.0] - 2026-08-28

### Dodano

- `MCP globalne`: pojedynczy serwer, po rozwinięciu, pokazuje teraz każdy projekt folderu ze wspólnymi ustawieniami osobno, z własnym checkboxem — nie jeden zbiorczy wiersz reprezentujący cały folder. Odznaczenie projektu, który dziś dziedziczy ustawienia folderu, pyta o potwierdzenie i przełącza go na `Własne ustawienia` (zaczynając od dokładnie tego, co ma dziś — skille, serwery MCP, dokument, i to co folder wyłączał globalnie), zamiast zmieniać coś wszystkim projektom folderu naraz.
- Przy nazwie każdego serwera — linki `Wyłącz wszędzie` / `Włącz wszędzie`, które stosują wybór do wszystkich folderów i samodzielnych projektów jedną akcją, bez klikania każdego checkboxa osobno.

### Naprawiono

- Folder ze wspólnymi ustawieniami i projekt, który się z niego wypisał na własne ustawienia (ten sam fizyczny katalog), trafiały w `MCP globalne` do dwóch osobnych grup tylko dlatego, że przypadkiem nosiły tę samą nazwę — wyglądało to jak dwa niepowiązane wpisy zamiast jednego folderu z kilkoma projektami.

## [0.14.0] - 2026-08-28

### Dodano

- Nowa zakładka „MCP globalne”: przegląd serwerów, które Codex (`~/.codex/config.toml`, dzielony z aplikacją ChatGPT Desktop i wtyczką IDE) albo Claude Code (zasięg „user” w `~/.claude.json`) ładują automatycznie w każdym projekcie. Agentbox tylko je czyta — nigdy nie edytuje tych plików — i pozwala wyłączyć wybrany serwer dla jednego folderu albo projektu, bez ruszania globalnej definicji: dla Codexa dopisuje samo `enabled = false` bez powtarzania `command`/`args`, dla Claude Code nazwę w `disabledMcpServers` w `.claude/settings.local.json`, obok reszty ustawień w tym pliku. Lista grupuje projekty tak samo jak zakładka `Projekty` — folder ze wspólnymi ustawieniami to jedna decyzja dla wszystkich jego projektów, reszta jest pogrupowana wizualnie po katalogu z osobnym przełącznikiem każdy. Przyciski `Synchronizuj` przy każdym wierszu i zbiorczy na górze zakładki zapisują zmianę na dysku od razu, tym samym mechanizmem podglądu i transakcji co reszta synchronizacji.
- CLI: `agentbox mcp global list|disable|enable <projekt>` — ten sam mechanizm z terminala.

## [0.13.1] - 2026-08-27

### Zmieniono

- Projekt należący do obserwowanego folderu, który ma włączone własne ustawienia zamiast dziedziczyć je z folderu, jest teraz od razu widoczny na liście `Projekty` — plakietka „Własne ustawienia” przy nazwie, z podpowiedzią która przypomina, że zmiana w folderze go nie obejmie. Dotąd było to widać tylko po otwarciu edytora tego projektu.

## [0.13.0] - 2026-08-27

### Dodano

- Nowa sekcja „Dokumenty”: biblioteka współdzielonych tekstów `AGENTS.md`, tagowana i przypisywana do projektów tak samo jak skille i serwery MCP (wprost albo przez tag). `CLAUDE.md` nie trzeba pisać osobno — Agentbox generuje go automatycznie jako jednolinijkowy import `@AGENTS.md` (oficjalnie udokumentowany mechanizm Claude Code), więc jeden tekst obsługuje oba narzędzia bez duplikacji. Oba pliki zawsze synchronizują się razem, z tym samym pełnym nadpisaniem, backupem i rollbackiem co reszta projektu, i tą samą ochroną ręcznie napisanych plików przed nadpisaniem. CLI: `agentbox docs list|new|tag|delete|assign|preview|sync`.
- Skille i serwery MCP są teraz konsekwentnie sortowane alfabetycznie — w zakładkach Biblioteka/MCP oraz na wszystkich listach wyboru w edytorach projektów i folderów.

## [0.12.0] - 2026-08-27

### Dodano

- CLI: `agentbox delete <skill>`, `agentbox project remove <nazwa> [--clean]` i `agentbox mcp server remove <nazwa>` — dotąd usuwanie skilli, projektów i serwerów MCP było możliwe wyłącznie w GUI.
- Pełny backup lokalny powstaje teraz automatycznie raz dziennie (dopóki włączona jest automatyzacja w `Backup → Automatyzacja`), zamiast wymagać ręcznego kliknięcia. To jedyny mechanizm chroniący projekty i sekrety, więc łatwo było o nim zapomnieć. Zachowywanych jest 14 ostatnich kopii, starsze są usuwane automatycznie.
- `MCP → Importuj z JSON` ma teraz przycisk „Jaki format?” z przykładem wszystkich trzech obsługiwanych wariantów wklejanego JSON-a.
- Dokumentacja odtwarzania biblioteki na nowym Macu opisuje wprost, jak dostarczyć `mcp-secrets.json` poza Gitem (kopia z pełnego backupu przez AirDrop) — sekrety MCP celowo nie trafiają do repozytorium backupu, więc dotąd trzeba było się domyślić, że wymagają osobnego kroku.

### Usunięto

- Asystent AI do generowania configu MCP z instrukcji (OpenAI/Anthropic) — rzadko używana funkcja, spory kawałek UI w Ustawieniach i w oknie importu. Import z gotowego JSON-a zostaje, teraz jako `Importuj z JSON`.
- Martwy kod po starych presetach MCP (`presets`, `projectPresetIDs`) i nieużywanych polach `group`/`profile` serwera MCP — pozostałość po funkcji usuniętej w 0.3.1, którą aplikacja dotąd bezcelowo dźwigała dalej. Biblioteki, które jeszcze mają stare przypisania przez presety, migrują się automatycznie przy pierwszym otwarciu (przypisanie trafia do bezpośrednich serwerów projektu, nic nie znika).
- Ramowanie „MVP” w README — projekt ma już kilkanaście wydań i codzienne użycie.

## [0.11.2] - 2026-08-27

### Zmieniono

- Przegląd wizualny GUI: wspólna skala odstępów i ról typograficznych (`DesignSystem.swift`), jeden neutralny styl tagów zamiast siedmiu losowych kolorów z hasha nazwy, wspólny komponent `MetaBadge` na drobne fakty (typ transportu, narzędzie) odróżniony od realnych statusów (aktualizacja, błąd synchronizacji). Wiersze list (skille, projekty, serwery MCP) mają teraz stały dwuliniowy układ — nazwa i jedna najważniejsza odznaka na górze, metadane i tagi niżej, akcje drugorzędne schowane w menu „⋯”. Biblioteka i MCP używają jednego paska akcji, który zamienia się w pasek zaznaczenia zamiast dokładać drugi rząd przycisków.
- Pasek boczny: „Biblioteka” nazywa się teraz „Skille” (tam faktycznie są skille), kolejność sekcji dopasowana do tego, jak często są otwierane (Skille, MCP, Globalne, Projekty, Backup, Ustawienia), a „Backup” i „Odzyskiwanie” scalone w jedną sekcję — to jedno pytanie („jak chronię i odzyskuję dane”) rozbite dotąd na dwie pozycje w menu i cztery różne mechanizmy.
- `Sources/SkillboxApp/main.swift` (1864 linii) rozbite na pliki per widok (`LibraryView.swift`, `ProjectsView.swift`, `ProjectEditors.swift`, `MCPView.swift`, `GlobalSyncView.swift`, `BackupView.swift`, `SettingsView.swift`, `SharedSheets.swift`, `App.swift`, `AppModel.swift`, `DesignSystem.swift`) — bez zmiany zachowania, tylko podział pliku.

## [0.11.1] - 2026-08-26

### Zmieniono

- Pasek filtrów w Bibliotece (tag, grupowanie, sortowanie, rozwijanie grup, sprawdzanie aktualizacji) zwinięty do jednego menu „Filtruj i sortuj” zamiast pięciu osobnych, zawsze widocznych kontrolek — ten sam wzorzec co „Uporządkuj” we Finderze czy Mailu. Wąska kolumna listy nie musi już mieścić ich wszystkich naraz, co usuwa obcinanie się etykiet przy typowej szerokości okna.

## [0.11.0] - 2026-08-26

### Dodano

- W zakładce MCP checkboxy przy serwerach pozwalają zaznaczyć kilka naraz i dodać im tagi jedną operacją — `Dodaj tagi (N)` w pasku akcji, tak samo jak w Bibliotece.

### Zmieniono

- `Edytuj wszystko jako JSON` zapisuje teraz jednym kliknięciem — bez kroku analizy, zaznaczania serwerów i klasyfikacji pól. Ta ceremonia zostaje tam, gdzie jest potrzebna: w `Importuj lub użyj AI`, czyli przy wklejaniu configu z zewnątrz.
- W trybie JSON edytora pojedynczego serwera znika sekcja `Zmienne i nagłówki` — te same wartości nie pokazują się już drugi raz w dwóch formatach naraz.
- Zakładka Globalne korzysta teraz z tych samych komponentów wyboru skilli i tagów co Projekty, foldery nadrzędne i `Dodaj wiele` — spójny wygląd zamiast osobnej implementacji.
- Ujednolicono nazwę przycisku czyszczenia zaznaczenia (`Wyczyść`) we wszystkich miejscach, gdzie można zaznaczać wiele pozycji.

### Naprawiono

- Okno dodawania tagów pokazywało „Wybrano N skilli” nawet przy zaznaczeniu serwerów MCP.

## [0.10.0] - 2026-08-26

### Dodano

- `MCP → Szczegóły → JSON` edytuje `command`/`args`/`url`/`env`/`headers` jednego serwera jako zwykły tekst, a `Edytuj wszystko jako JSON` na liście serwerów robi to samo dla całej konfiguracji naraz, wypełnione aktualnym stanem. Zapis nadpisuje po nazwie serwery, których dotyczy, i zostawia resztę bez zmian.
- Pola MCP — łącznie z sekretami — pokazują teraz wartość wprost zamiast maski `••••••••`. Agentbox jest lokalną aplikacją dla jednej osoby, więc nie ma powodu chować własnych danych przed sobą; typ pola (`Zmienna systemowa` / `Tylko na tym Macu` / `Zwykła wartość`) nadal decyduje, czy wartość może trafić do backupu Git, teraz widoczne wprost w samej nazwie typu zamiast w osobnym ostrzeżeniu.

### Naprawiono

- Import repozytorium Git z więcej niż jednym konfliktującym skillem tracił cały import: jeden identyfikator kolidujący z istniejącym skillem z innego źródła przerywał pętlę, zanim cokolwiek trafiło do zapisu, więc nawet poprawnie przetworzone wcześniej skille nigdy nie lądowały w bibliotece. Konfliktujący albo niepoprawny kandydat jest teraz pomijany z komunikatem, a reszta partii importuje się i zapisuje normalnie.
- Ponowne dodanie tego samego repozytorium Git innym, równoważnym zapisem adresu (np. z końcówką `.git` zamiast bez niej) było traktowane jak zupełnie inne źródło i kończyło się odrzuceniem jako duplikat zamiast aktualizacji.

## [0.9.5] - 2026-08-26

### Naprawiono

- Poprawka menu bocznego z 0.9.4 nadal nie pozwalała zmieniać sekcji: opcjonalne zaznaczenie listy dostało tagi o niewłaściwym, również opcjonalnym typie. Wiersze ponownie używają wartości `SectionKind`, której oczekuje `List(selection:)`.

## [0.9.4] - 2026-08-26

### Naprawiono

- Po dodaniu plakietki wykrytych projektów boczne menu przestało reagować na kliknięcia w sekcje, między innymi MCP, Backup i Ustawienia. Plakietka jest teraz zwykłym, warunkowym elementem wiersza i nie przechwytuje obszaru klikalnego nawigacji.

## [0.9.3] - 2026-08-26

### Naprawiono

- Przejęcie skilla z projektu nie odblokowywało synchronizacji tego projektu. Skill po `Przejmij skille z projektu…` był w bibliotece, ale jego katalog w projekcie nadal liczył się jako obcy — przypisanie przejętego skilla kończyło się błędem `istnieje i nie jest zarządzany przez Agentbox`, a projekt pokazywał status `Zablokowany`. Katalog identyczny bajt w bajt z kopią biblioteczną przechodzi teraz pod zarząd Agentbox przy pierwszej synchronizacji, dokładnie tak, jak obiecywała dokumentacja. Katalog o innej zawartości nadal zatrzymuje synchronizację. Pliki `.DS_Store` nie wpływają na porównanie.
- Synchronizacja tworzyła puste pliki w każdym projekcie, także bez wybranych skilli i serwerów MCP: `.mcp.json` z pustym `mcpServers`, `opencode.json`, `.codex/config.toml` z samymi znacznikami oraz puste manifesty. `Usuń i posprzątaj pliki` zostawiało je w repozytorium, wbrew własnej obietnicy. Pliki i manifesty powstają teraz tylko wtedy, gdy jest co do nich zapisać; puste szkielety pozostawione przez starsze wersje znikają przy najbliższej synchronizacji, a sprzątanie usuwa plik, który w całości pochodził z Agentbox. Wpisy użytkownika w tych plikach pozostają nietknięte, a plik, w którym Agentbox niczym nie zarządza, nie jest już przepisywany ani formatowany na nowo.
- Odznaczenie narzędzia w projekcie osierocało jego pliki: katalogi skilli, manifesty i wpisy MCP odznaczonego narzędzia zostawały w repozytorium na zawsze. Podgląd i synchronizacja obejmują teraz także narzędzia z pozostałym po sobie manifestem — najbliższa synchronizacja sprząta ich pliki, a `Usuń i posprzątaj pliki` czyści je razem z resztą.
- Wyszukiwarka w Bibliotece nie znajdowała skilla po nazwie, tylko po identyfikatorze i tagach — wbrew podpowiedzi `Nazwa lub tag` w polu wyszukiwania.

### Dodano

- Edytor serwera MCP ostrzega, gdy pole z zapisanym sekretem zmienia typ na `Zwykła wartość`: dotychczasowy sekret zostałby przeniesiony jawnym tekstem do `mcp.json`, który trafia do backupu Git.

## [0.9.2] - 2026-08-26

### Naprawiono

- Wykrywanie nowych podfolderów z 0.9.0 działało tylko przy uruchomieniu aplikacji i po zmianie danych. Repozytorium sklonowane przy otwartym Agentbox nie pojawiało się aż do restartu, a przycisk `Sprawdź stan` sprawdzał wyłącznie stan projektów względem biblioteki i nowych folderów nie szukał. Skanowanie odpala się teraz także po powrocie do aplikacji z innego okna — czyli dokładnie wtedy, gdy użytkownik wraca z terminala po `git clone` — oraz na żądanie przyciskiem `Sprawdź stan`.
- `Sprawdź stan` był nieaktywny, gdy na liście nie było jeszcze żadnego projektu. Folder nadrzędny bez projektów nie miał jak zaproponować swoich podfolderów; przycisk działa teraz, gdy jest choć jeden folder nadrzędny.

- Podfolder odznaczony w `Dodaj wiele` był proponowany ponownie zaraz po dodaniu, mimo że odznaczenie jest odpowiedzią, a nie odłożonym pytaniem. Podfoldery obecne w chwili tworzenia folderu nadrzędnego są teraz uznawane za znane; `nowy` znaczy `pojawił się od tej chwili`. Zachowanie wyłącza opcja `Pytaj tylko o podfoldery, które pojawią się od teraz`, a `Przywróć pominięte` przywraca je wszystkie.

### Dodano

- Liczba wykrytych podfolderów jest widoczna jako plakietka przy `Projekty` w menu bocznym, więc pytanie nie czeka niezauważone w zakładce, do której nikt akurat nie zagląda.

## [0.9.1] - 2026-08-26

### Naprawiono

- Wspólne ustawienia folderu nadrzędnego z 0.9.0 były nieosiągalne dla projektów dodanych wcześniej. Folder nadrzędny mogła utworzyć wyłącznie opcja `Dodaj wiele`, więc kto miał już projekty na liście, nie widział przycisku `Ustawienia folderu` i nie miał jak ustawić wspólnych skilli ani MCP. Nagłówek grupy projektów ma teraz przycisk `Wspólne ustawienia…`, który zamienia istniejący folder w nadrzędny. Formularz startuje od sumy tego, czego projekty w folderze już używają, a przy każdym z nich widać, co się zmieni; odznaczony projekt zostaje w folderze z własnymi ustawieniami.
- CLI: `agentbox project root-adopt <nazwa> <folder> [--skills a,b] [--tags x] [--keep-own projekt]`.

### Zmieniono

- `agentbox refresh` kończy się blokiem `PODSUMOWANIE` zamiast pojedynczej linii gubiącej się na końcu długiej listy. Blok pokazuje zaktualizowane skille, nazwę backupu lokalnego, skrót wyniku backupu Git i bilans projektów. Projekt cofnięty po błędzie oraz projekty pominięte po nim są teraz wymienione z nazwy — wcześniej widać je było wyłącznie w środku listy, więc długi przebieg mógł skończyć się wyglądając na udany.

## [0.9.0] - 2026-08-26

### Dodano

- Ustawienia wspólne dla folderu nadrzędnego. `Dodaj wiele` zapisuje teraz narzędzia, skille, tagi, serwery MCP, wykluczenia i opcję `.gitignore` na samym folderze, a jego podfoldery je dziedziczą — jedna zmiana obejmuje wszystkie projekty w folderze zamiast edycji każdego z osobna. Pojedynczy projekt może przejść na własne ustawienia przełącznikiem w swoim edytorze; formularz startuje wtedy od tego, co dotąd dziedziczył, więc samo odłączenie niczego nie zmienia. Odznaczenie opcji przy dodawaniu wraca do dawnego zachowania z kopią ustawień w każdym projekcie.
- Wykrywanie nowych podfolderów. Folder nadrzędny jest sprawdzany przy każdym odświeżeniu listy projektów, a nowy podfolder — na przykład świeżo sklonowane repozytorium — pojawia się jako pytanie nad listą: dodać i zsynchronizować, dodać bez synchronizacji, czy pomijać. Odmowa jest zapamiętywana, tak samo jak usunięcie projektu z obserwowanego folderu, więc to samo pytanie nie wraca przy każdym uruchomieniu.
- `Biblioteka → Napisz własny` tworzy skill bez zakładania katalogu na dysku i bez repozytorium: wystarczy wpisać albo wkleić treść. Agentbox dopisuje nagłówek YAML z nazwą i opisem, a wklejony plik z własnym blokiem `---` zapisuje bez zmian. Taki skill jest lokalny, więc pozostaje edytowalny w aplikacji.
- CLI: `agentbox new <id> [--name] [--description] [--tags] [--file plik|-]` oraz `agentbox project root-add|roots|scan|adopt-new|ignore-new|unignore`.

### Naprawiono

- Biblioteka w katalogu, którego ścieżkę system zapisuje inaczej po standaryzacji (np. `/private/tmp/...`), odrzucała edycję i usuwanie skilla komunikatem `Niebezpieczna ścieżka`. Sprawdzana jest teraz sama nazwa skilla, a nie wynik porównania dwóch różnie znormalizowanych ścieżek.

### Zmieniono

- Edytor projektu i formularz `Dodaj wiele` korzystają z tego samego zestawu ustawień, więc `Dodaj wiele` obsługuje teraz również wykluczenia i opcję `.gitignore`.
- `project set` i `mcp assign` odmawiają zmiany projektu korzystającego z ustawień folderu nadrzędnego zamiast zapisywać wybór, którego synchronizacja i tak nie czyta.

## [0.8.1] - 2026-08-25

### Naprawiono

- W edytorze projektu serwer MCP albo skill zaznaczony wcześniej ręcznie wyglądał inaczej niż taki sam wciągnięty tagiem: pozostawał zwykłym zaznaczeniem zamiast zablokowanej pozycji tagu. Żeby zobaczyć go jako wybranego przez tag, trzeba było odznaczyć wszystko i wybrać tag jeszcze raz. Teraz tag ma pierwszeństwo od razu, a ręczne zaznaczenie zostaje pod spodem i wraca po odznaczeniu tagu.
- Sekcja `Wykluczenia` pomijała skille, które były jednocześnie zaznaczone ręcznie i wciągane tagiem — po zablokowaniu ich pola nie było już jak usunąć takiego skilla z projektu. Wykluczenie zdejmuje teraz także ręczne zaznaczenie, więc w danych nie zostaje martwy wpis.
- Dopasowanie tagów w edytorze projektu ignoruje wielkość liter, tak jak robi to synchronizacja.

### Zmieniono

- Zapis projektu — z aplikacji i z CLI — nie trzyma już pojedynczych zaznaczeń skilli i serwerów MCP, które i tak wciąga wybrany tag, ani skilli wpisanych na listę wykluczeń. Do projektu wchodzi dokładnie to samo co wcześniej, ale po usunięciu tagu pozycja nie zostaje w projekcie przez zapomniane zaznaczenie sprzed tagowania. Stare przypisania czyszczą się przy najbliższym zapisie projektu.

## [0.8.0] - 2026-08-25

### Dodano

- W edytorze projektu zaznaczenie tagu — skilla albo MCP — zaznacza i blokuje od razu odpowiednie pozycje na liście `Pojedyncze skille`/`Pojedyncze serwery MCP`, więc widać, co dokładnie wchodzi przez tag, bez zaglądania do osobnej sekcji.

### Naprawiono

- Status projektów w zakładce `Projekty` nie był odświeżany po dodaniu tagu do skilla, edycji tagów serwera MCP ani dodaniu/usunięciu serwera — badge pokazywał stary stan (np. `Aktualny`), dopóki użytkownik nie kliknął `Sprawdź stan` albo nie zrobił czegoś bezpośrednio na projekcie. Sama synchronizacja zawsze liczyła się poprawnie na świeżo; teraz status odświeża się automatycznie po każdej takiej zmianie.

## [0.7.2] - 2026-08-24

### Naprawiono

- Tagi dopasowują się niezależnie od wielkości liter. Serwer MCP z tagiem `SEO` był cicho pomijany przy synchronizacji, bo przypisanie projektu zapisywało tag jako `seo`. Tagi serwerów i projektów są teraz zapisywane małymi literami, a porównanie ignoruje wielkość liter także dla danych zapisanych wcześniej.
- Zawieszona operacja Git nie blokuje już aplikacji na stałe. Gdy proces potomny (np. `ssh` na martwym połączeniu) trzymał otwarty potok po przekroczeniu limitu czasu, każda kolejna operacja wisiała aż do restartu aplikacji. Limit czasu przerywa teraz operację niezależnie od procesów potomnych, a `ssh` dostaje dodatkowo `ConnectTimeout=30`.
- Import kolekcji skilli z Git zapisuje katalog raz, a nie osobno dla każdego skilla. Wcześniej import kilkunastu skilli zużywał wszystkie sloty snapshotów odzyskiwania, a błąd w połowie importu zostawiał katalog zapisany częściowo. To samo dotyczy przejmowania wielu skilli z projektu.
- Gdy folder biblioteki jest niedostępny (odłączony dysk, brak uprawnień), aplikacja pokazuje komunikat i przycisk do Ustawień zamiast pustej biblioteki wyglądającej jak utrata danych.
- `mcp-secrets.json` od pierwszego bajtu ma uprawnienia tylko dla właściciela; wcześniej przez moment po zapisie miał uprawnienia domyślne.
- `Usuń i posprzątaj pliki` zabiera także opróżniony katalog `.skillbox/` z folderu projektu.
- Podgląd synchronizacji nie obiecuje już kopii w `.skillbox/mcp-backups` — te kopie zniknęły w 0.7.1.

## [0.7.1] - 2026-08-24

### Zmieniono

- Agentbox nie prowadzi już historii kopii zapasowych w folderach projektów. Kopia potrzebna do cofnięcia nieudanego zapisu powstaje w katalogu tymczasowym i znika po operacji, więc bezpieczeństwo transakcji zostaje bez zmian. Katalogi `.skillbox/sync-backups/` i `.skillbox/mcp-backups/` zostawione przez wcześniejsze wersje są usuwane przy najbliższej synchronizacji. W repozytorium zostają wyłącznie manifesty własności.
- Stan projektu odtwarza się przez `Usuń i posprzątaj pliki` (albo `agentbox project unsync`) i ponowną synchronizację z biblioteki. Z sekcji `Odzyskiwanie` znika lista `Backupy synchronizacji projektów`; pozostają snapshoty biblioteki i pełny backup lokalny.

### Naprawiono

- Projekt, w którym nic się nie zmieniło, nie jest już przepisywany. Wcześniej jedno `Synchronizuj wszystkie projekty` dotykało każdego projektu, nawet gdy zapisywało identyczne bajty. Taki projekt jest teraz raportowany jako `Bez zmian`.
- Decyzja o pominięciu zapisu porównuje zawartość katalogów, a nie znaczniki czasu — skill zmieniony w tej samej sekundzie co ostatnia synchronizacja nadal zostanie skopiowany.
- Pominięcie zapisu odświeża manifest, więc status projektu nie pokazuje driftu, którego nie ma.

## [0.7.0] - 2026-08-24

### Dodano

- Status każdego projektu na liście: aktualny, liczba zmian do synchronizacji, zablokowany albo brak folderu. `Sprawdź stan` w aplikacji, `agentbox project status` w terminalu.
- Edycję `SKILL.md` w aplikacji dla skilli dodanych z dysku. Zapis oznacza projekty z tym skillem jako nieaktualne. Skille z Git pozostają tylko do odczytu, bo aktualizacja zastąpiłaby zmiany.
- Przejmowanie skilli z projektu do biblioteki — katalogi ze `SKILL.md`, które blokowały synchronizację, można teraz dodać jednym kliknięciem zamiast je kasować. W terminalu `agentbox project adopt <nazwa> [--yes]`.
- Sprzątanie plików przy usuwaniu projektu: `Usuń i posprzątaj pliki` oraz `agentbox project unsync <nazwa>` usuwają wyłącznie to, co Agentbox ma w swoich manifestach.
- Wykluczenia skilli per projekt — skill wciągnięty przez tag można pominąć w jednym projekcie.
- Opcjonalne dopisywanie wygenerowanych plików MCP do `.gitignore` projektu, dla ochrony całego zespołu, a nie tylko lokalnego klona.

### Naprawiono

- Ponowny import serwera MCP nie zostawia już osieroconych sekretów w `mcp-secrets.json` ani w pełnych backupach.
- Konflikt w `config.toml` Codeksa jest wykrywany również dla `[mcp_servers."nazwa"]` w cudzysłowie; wcześniej powstawał duplikat tabeli, którego Codex nie parsował.
- Serwer MCP w Codeksie może mieć inną nazwę zmiennej po stronie serwera i hosta — Agentbox generuje `env_vars = [{ name = "...", source = "..." }]` zamiast zgłaszać błąd.
- Pojawienie się `opencode.jsonc` nie zostawia już osieroconych wpisów w `opencode.json`; stary plik jest sprzątany w tej samej transakcji.
- Usunięcie skilla lub projektu zapisuje wszystkie pliki pod jednym snapshotem i wycofuje się w całości przy błędzie. Wcześniej jedna operacja zużywała 2–3 z 10 slotów odzyskiwania.
- Backupy synchronizacji mają budżet rozmiaru, nie tylko limit dziesięciu kopii.

### Zmieniono

- Przyciski akcji przeniesione z dołu na górę każdej sekcji i ujednolicone: jedna akcja główna, reszta w tym samym stylu.
- Podgląd pokazuje w `Aktualizacje` tylko skille, które faktycznie się zmieniły, zamiast wszystkich obecnych w projekcie.
- `agentbox` ma nowe polecenia `project status`, `project adopt`, `project unsync` i `sync all`, a jego logika jest pokryta testami.

## [0.6.0] - 2026-08-24

### Dodano

- Sekcję `Globalne`: skille wybrane pojedynczo lub tagami można zsynchronizować do katalogów użytkownika (`~/.claude/skills`, `~/.codex/skills`, `~/.config/opencode/skills`). Wybór jest zapisywany, a podgląd pokazuje zmiany przed zapisem.
- Odtworzenie biblioteki ze zdalnego repozytorium Git w `Backup` oraz `agentbox restore --remote <adres>`. Projekty, lokalne ścieżki i sekrety tego Maca pozostają bez zmian, a przed zapisem powstaje pełny backup lokalny.
- `agentbox sync all` oraz `agentbox sync global` w CLI.

### Naprawiono

- Synchronizacja nie zastępuje już katalogu skilla, którego nie ma w manifeście Agentbox. Ręcznie napisany skill o tej samej nazwie zatrzymuje synchronizację zamiast zostać skasowany — ta sama zasada, która chroniła dotąd wyłącznie wpisy MCP.
- `agentbox sync project` używa tej samej ścieżki transakcyjnej co GUI, więc tworzy backup i wycofuje zmiany po błędzie.
- Git i SSH uruchamiane przez Agentbox nie mogą już czekać na hasło: pytania interaktywne są wyłączone, a każde polecenie ma limit czasu. Wcześniej prywatne repozytorium mogło zablokować aplikację na stałe.

### Zmieniono

- `Synchronizuj wszystkie projekty` pokazuje wynik dla każdego projektu osobno: zsynchronizowany, cofnięty po błędzie albo pominięty. Błąd zatrzymuje serię, zamiast pozostawiać nieznany stan.
- `agentbox sync project` synchronizuje teraz skille i MCP razem, zgodnie z zachowaniem GUI.

## [0.5.1] - 2026-08-24

### Zmieniono

- Uporządkowano listę projektów: grupy folderów są lżejsze wizualnie, zwijane i mają licznik projektów oraz akcje rozwijania wszystkich grup.
- Uproszczono import MCP przez usunięcie nieużywanego automatycznego wykrywania profili.
- Usunięto martwe API i ujednolicono bezpieczny zapis lokalnych sekretów MCP.

## [0.5.0] - 2026-08-24

### Dodano

- Grupowanie listy projektów według bezpośredniego folderu nadrzędnego.
- Podgląd i synchronizację wszystkich projektów z jednego miejsca, z walidacją całego planu przed pierwszym zapisem.

## [0.4.2] - 2026-08-24

### Zmieniono

- Skrypt publikacji GitHub Release czyści lokalne artefakty `dist/` dopiero po potwierdzonym uploadzie DMG.

### Naprawiono

- Krytyczny błąd pakowania 0.4.1, w którym CLI `agentbox` nadpisywało plik GUI `Agentbox` na systemach plików nierozróżniających wielkości liter.
- CLI jest przechowywane w osobnym katalogu `Contents/Helpers`, a build odrzuca identyczne pliki wykonywalne GUI i CLI.

## [0.4.1] - 2026-08-24

### Dodano

- Binarkę CLI do bundla aplikacji i obrazu DMG.
- Instalację polecenia `agentbox` w `/usr/local/bin` z poziomu ustawień aplikacji.
- Sprawdzanie i pobieranie wyłącznie dostępnych aktualizacji skilli Git przez `agentbox update --all`.
- Komendę `agentbox refresh`, która aktualizuje skille, tworzy backup lokalny i Git oraz synchronizuje wszystkie projekty.

### Naprawiono

- Dokumentację CLI, która wcześniej sugerowała, że polecenie jest dostępne globalnie bez instalacji.

## [0.4.0] - 2026-08-24

### Dodano

- Pełne zarządzanie klasyfikacją zmiennych i nagłówków istniejących serwerów MCP.
- Dodawanie, usuwanie i konwersję pól między zmienną systemową, sekretem lokalnym i zwykłą wartością.
- Pełne lokalne backupy w czytelnym folderze `backups/full/` wraz ze skillami, projektami, MCP i sekretami.
- Przywracanie i usuwanie pełnych backupów z interfejsu oraz rollback nieudanego przywracania.
- Kompletną instrukcję CLI z listą poleceń, opcjami i przykładami.

### Bezpieczeństwo

- Zapis konfiguracji MCP i sekretów jest jedną operacją z rollbackiem.
- Wartości istniejących sekretów pozostają zamaskowane w interfejsie.
- Folder `backups/` jest wyłączany z backupu Git, a lokalne kopie zawierające sekrety mają ograniczone uprawnienia.

## [0.3.2] - 2026-08-24

### Dodano

- Stałą informację o wersji i numerze buildu w dolnej części paska bocznego.

### Naprawiono

- Sprawdzanie aktualizacji dodaje unikalny parametr do adresu appcastu, aby nie używać nieaktualnego cache GitHub lub URLSession.

## [0.3.1] - 2026-08-24

### Dodano

- Tagi serwerów MCP i dynamiczne przypisywanie serwerów do projektów według tagów.
- Wybór dowolnej liczby pojedynczych serwerów MCP w edytorze projektu i imporcie wielu projektów.
- Listę już używanych tagów przy tagowaniu skilli i serwerów MCP.

### Zmieniono

- Presety i wymuszony wybór jednego wariantu MCP zostały zastąpione bezpośrednim wyborem serwerów oraz tagami.
- Stare przypisania presetów są odczytywane jako konkretne serwery i migrowane przy zapisie projektu.

## [0.3.0] - 2026-08-24

### Dodano

- Sekcję `Odzyskiwanie` w GUI z listą i przywracaniem snapshotów biblioteki.
- Metadane backupów synchronizacji oraz możliwość cofnięcia projektu do stanu sprzed wybranej synchronizacji.
- Automatyczną kopię aktualnego stanu przed każdą operacją przywracania.
- Testy przywracania metadanych biblioteki i plików projektu.
- Automatyczne, podpisane kryptograficznie aktualizacje aplikacji przez Sparkle i GitHub Releases.
- Ręczne sprawdzanie aktualizacji z menu aplikacji i ustawienia automatycznego pobierania.
- Dodawanie wielu projektów z podfolderów jednego katalogu ze wspólnym zestawem narzędzi, skilli, tagów i MCP.

### Zmieniono

- Budowanie DMG usuwa wcześniejsze lokalne obrazy `Agentbox-*.dmg` i `.DS_Store` z `dist/`.

## [0.2.0] - 2026-08-24

### Dodano

- Pełny podgląd synchronizacji skilli i MCP dla każdego obsługiwanego narzędzia.
- Jawny wybór klasyfikacji zmiennych i nagłówków MCP: zmienna systemowa, sekret lokalny albo zwykła wartość.
- Historię sukcesów i błędów z bieżącej sesji aplikacji.
- Rotacyjne snapshoty plików danych biblioteki w `.agentbox-snapshots/`.
- Transakcyjną synchronizację całego projektu z backupem i automatycznym rollbackiem.
- Rotacyjne backupy synchronizacji projektu w `.skillbox/sync-backups/`.
- Instrukcję użytkownika opisującą sekrety, synchronizację, odzyskiwanie danych i backup Git.
- Testy ręcznej klasyfikacji wartości MCP oraz rollbacku synchronizacji między narzędziami.

### Zmieniono

- Synchronizacja skilli i MCP jest wykonywana jako jedna operacja zamiast dwóch niezależnych zapisów.
- Manifest skilli jest aktualizowany dopiero po poprawnym wykonaniu wszystkich operacji dla danego katalogu.
- Zastępowanie katalogu skilla zachowuje poprzednią kopię do chwili udanego zapisu nowej wersji.
- Folder snapshotów biblioteki jest automatycznie wyłączany z backupu Git.

### Naprawiono

- Błędy usuwania starych skilli nie są już bezgłośnie ignorowane.
- Nieudana synchronizacja późniejszego narzędzia nie pozostawia zmian wykonanych wcześniej w tym samym projekcie.

### Bezpieczeństwo

- Klasyfikacja sekretów nie opiera się już wyłącznie na heurystyce — użytkownik zatwierdza lub zmienia typ każdego importowanego pola.
- Snapshoty biblioteki nie zawierają `mcp-secrets.json`.

## [0.1.1] - 2026-08-23

### Dodano

- Natywną aplikację macOS i CLI do zarządzania skillami oraz konfiguracjami MCP.
- Import skilli z lokalnych katalogów, repozytoriów Git i linków do folderów GitHub.
- Tagi, filtrowanie, grupowanie i sprawdzanie aktualizacji skilli.
- Projekty oraz synchronizację skilli dla Claude Code, Codex i OpenCode.
- Serwery MCP, presety, profile, import JSON i przygotowywanie konfiguracji z pomocą OpenAI lub Anthropic.
- Bezpieczne scalanie zarządzanych wpisów MCP z ręczną konfiguracją projektu.
- Lokalne kopie plików MCP przed synchronizacją.
- Lokalny i zdalny backup Git biblioteki bez sekretów i ścieżek projektów.
- Obraz instalacyjny DMG podpisany ad-hoc.

[Unreleased]: https://github.com/kacperpaluch/agentbox/compare/v0.62.0...HEAD
[0.62.0]: https://github.com/kacperpaluch/agentbox/compare/v0.61.0...v0.62.0
[0.61.0]: https://github.com/kacperpaluch/agentbox/compare/v0.60.0...v0.61.0
[0.60.0]: https://github.com/kacperpaluch/agentbox/compare/v0.59.1...v0.60.0
[0.59.1]: https://github.com/kacperpaluch/agentbox/compare/v0.59.0...v0.59.1
[0.59.0]: https://github.com/kacperpaluch/agentbox/compare/v0.58.0...v0.59.0
[0.58.0]: https://github.com/kacperpaluch/agentbox/compare/v0.57.0...v0.58.0
[0.57.0]: https://github.com/kacperpaluch/agentbox/compare/v0.56.0...v0.57.0
[0.56.0]: https://github.com/kacperpaluch/agentbox/compare/v0.55.0...v0.56.0
[0.55.0]: https://github.com/kacperpaluch/agentbox/compare/v0.54.2...v0.55.0
[0.54.2]: https://github.com/kacperpaluch/agentbox/compare/v0.54.1...v0.54.2
[0.54.1]: https://github.com/kacperpaluch/agentbox/compare/v0.54.0...v0.54.1
[0.54.0]: https://github.com/kacperpaluch/agentbox/compare/v0.53.0...v0.54.0
[0.53.0]: https://github.com/kacperpaluch/agentbox/compare/v0.52.0...v0.53.0
[0.52.0]: https://github.com/kacperpaluch/agentbox/compare/v0.51.1...v0.52.0
[0.51.1]: https://github.com/kacperpaluch/agentbox/compare/v0.51.0...v0.51.1
[0.51.0]: https://github.com/kacperpaluch/agentbox/compare/v0.50.0...v0.51.0
[0.50.0]: https://github.com/kacperpaluch/agentbox/compare/v0.49.1...v0.50.0
[0.49.1]: https://github.com/kacperpaluch/agentbox/compare/v0.49.0...v0.49.1
[0.49.0]: https://github.com/kacperpaluch/agentbox/compare/v0.45.1...v0.49.0
[0.45.1]: https://github.com/kacperpaluch/agentbox/compare/v0.45.0...v0.45.1
[0.45.0]: https://github.com/kacperpaluch/agentbox/compare/v0.44.0...v0.45.0
[0.44.0]: https://github.com/kacperpaluch/agentbox/compare/v0.43.0...v0.44.0
[0.43.0]: https://github.com/kacperpaluch/agentbox/compare/v0.42.3...v0.43.0
[0.42.3]: https://github.com/kacperpaluch/agentbox/compare/v0.42.2...v0.42.3
[0.42.2]: https://github.com/kacperpaluch/agentbox/compare/v0.42.1...v0.42.2
[0.42.1]: https://github.com/kacperpaluch/agentbox/compare/v0.42.0...v0.42.1
[0.42.0]: https://github.com/kacperpaluch/agentbox/compare/v0.41.0...v0.42.0
[0.41.0]: https://github.com/kacperpaluch/agentbox/compare/v0.40.0...v0.41.0
[0.40.0]: https://github.com/kacperpaluch/agentbox/compare/v0.39.2...v0.40.0
[0.39.2]: https://github.com/kacperpaluch/agentbox/compare/v0.39.1...v0.39.2
[0.39.1]: https://github.com/kacperpaluch/agentbox/compare/v0.39.0...v0.39.1
[0.39.0]: https://github.com/kacperpaluch/agentbox/compare/v0.38.1...v0.39.0
[0.38.1]: https://github.com/kacperpaluch/agentbox/compare/v0.38.0...v0.38.1
[0.38.0]: https://github.com/kacperpaluch/agentbox/compare/v0.37.0...v0.38.0
[0.37.0]: https://github.com/kacperpaluch/agentbox/compare/v0.36.0...v0.37.0
[0.36.0]: https://github.com/kacperpaluch/agentbox/compare/v0.35.0...v0.36.0
[0.35.0]: https://github.com/kacperpaluch/agentbox/compare/v0.34.0...v0.35.0
[0.34.0]: https://github.com/kacperpaluch/agentbox/compare/v0.33.0...v0.34.0
[0.33.0]: https://github.com/kacperpaluch/agentbox/compare/v0.32.0...v0.33.0
[0.32.0]: https://github.com/kacperpaluch/agentbox/compare/v0.31.0...v0.32.0
[0.31.0]: https://github.com/kacperpaluch/agentbox/compare/v0.30.3...v0.31.0
[0.30.3]: https://github.com/kacperpaluch/agentbox/compare/v0.30.2...v0.30.3
[0.30.2]: https://github.com/kacperpaluch/agentbox/compare/v0.30.1...v0.30.2
[0.30.1]: https://github.com/kacperpaluch/agentbox/compare/v0.30.0...v0.30.1
[0.30.0]: https://github.com/kacperpaluch/agentbox/compare/v0.29.1...v0.30.0
[0.29.1]: https://github.com/kacperpaluch/agentbox/compare/v0.29.0...v0.29.1
[0.29.0]: https://github.com/kacperpaluch/agentbox/compare/v0.28.0...v0.29.0
[0.28.0]: https://github.com/kacperpaluch/agentbox/compare/v0.27.0...v0.28.0
[0.27.0]: https://github.com/kacperpaluch/agentbox/compare/v0.26.1...v0.27.0
[0.26.1]: https://github.com/kacperpaluch/agentbox/compare/v0.26.0...v0.26.1
[0.26.0]: https://github.com/kacperpaluch/agentbox/compare/v0.25.0...v0.26.0
[0.25.0]: https://github.com/kacperpaluch/agentbox/compare/v0.24.0...v0.25.0
[0.24.0]: https://github.com/kacperpaluch/agentbox/compare/v0.23.0...v0.24.0
[0.23.0]: https://github.com/kacperpaluch/agentbox/compare/v0.22.0...v0.23.0
[0.22.0]: https://github.com/kacperpaluch/agentbox/compare/v0.21.2...v0.22.0
[0.21.2]: https://github.com/kacperpaluch/agentbox/compare/v0.21.1...v0.21.2
[0.21.1]: https://github.com/kacperpaluch/agentbox/compare/v0.21.0...v0.21.1
[0.21.0]: https://github.com/kacperpaluch/agentbox/compare/v0.20.3...v0.21.0
[0.20.3]: https://github.com/kacperpaluch/agentbox/compare/v0.20.2...v0.20.3
[0.20.2]: https://github.com/kacperpaluch/agentbox/compare/v0.20.1...v0.20.2
[0.20.1]: https://github.com/kacperpaluch/agentbox/compare/v0.20.0...v0.20.1
[0.20.0]: https://github.com/kacperpaluch/agentbox/compare/v0.19.3...v0.20.0
[0.19.3]: https://github.com/kacperpaluch/agentbox/compare/v0.19.2...v0.19.3
[0.19.2]: https://github.com/kacperpaluch/agentbox/compare/v0.19.1...v0.19.2
[0.19.1]: https://github.com/kacperpaluch/agentbox/compare/v0.19.0...v0.19.1
[0.19.0]: https://github.com/kacperpaluch/agentbox/compare/v0.18.9...v0.19.0
[0.18.9]: https://github.com/kacperpaluch/agentbox/compare/v0.18.8...v0.18.9
[0.18.8]: https://github.com/kacperpaluch/agentbox/compare/v0.18.7...v0.18.8
[0.18.7]: https://github.com/kacperpaluch/agentbox/compare/v0.18.6...v0.18.7
[0.18.6]: https://github.com/kacperpaluch/agentbox/compare/v0.18.5...v0.18.6
[0.18.5]: https://github.com/kacperpaluch/agentbox/compare/v0.18.4...v0.18.5
[0.18.4]: https://github.com/kacperpaluch/agentbox/compare/v0.18.3...v0.18.4
[0.18.3]: https://github.com/kacperpaluch/agentbox/compare/v0.18.2...v0.18.3
[0.18.2]: https://github.com/kacperpaluch/agentbox/compare/v0.18.1...v0.18.2
[0.18.1]: https://github.com/kacperpaluch/agentbox/compare/v0.18.0...v0.18.1
[0.18.0]: https://github.com/kacperpaluch/agentbox/compare/v0.17.1...v0.18.0
[0.17.1]: https://github.com/kacperpaluch/agentbox/compare/v0.17.0...v0.17.1
[0.17.0]: https://github.com/kacperpaluch/agentbox/compare/v0.16.1...v0.17.0
[0.16.1]: https://github.com/kacperpaluch/agentbox/compare/v0.16.0...v0.16.1
[0.16.0]: https://github.com/kacperpaluch/agentbox/compare/v0.15.2...v0.16.0
[0.15.2]: https://github.com/kacperpaluch/agentbox/compare/v0.15.1...v0.15.2
[0.15.1]: https://github.com/kacperpaluch/agentbox/compare/v0.15.0...v0.15.1
[0.15.0]: https://github.com/kacperpaluch/agentbox/compare/v0.14.0...v0.15.0
[0.14.0]: https://github.com/kacperpaluch/agentbox/compare/v0.13.1...v0.14.0
[0.13.1]: https://github.com/kacperpaluch/agentbox/compare/v0.13.0...v0.13.1
[0.13.0]: https://github.com/kacperpaluch/agentbox/compare/v0.12.0...v0.13.0
[0.12.0]: https://github.com/kacperpaluch/agentbox/compare/v0.11.2...v0.12.0
[0.11.2]: https://github.com/kacperpaluch/agentbox/compare/v0.11.1...v0.11.2
[0.11.1]: https://github.com/kacperpaluch/agentbox/compare/v0.11.0...v0.11.1
[0.11.0]: https://github.com/kacperpaluch/agentbox/compare/v0.10.0...v0.11.0
[0.10.0]: https://github.com/kacperpaluch/agentbox/compare/v0.9.5...v0.10.0
[0.9.5]: https://github.com/kacperpaluch/agentbox/compare/v0.9.4...v0.9.5
[0.9.4]: https://github.com/kacperpaluch/agentbox/compare/v0.9.3...v0.9.4
[0.9.3]: https://github.com/kacperpaluch/agentbox/compare/v0.9.2...v0.9.3
[0.9.2]: https://github.com/kacperpaluch/agentbox/compare/v0.9.1...v0.9.2
[0.9.1]: https://github.com/kacperpaluch/agentbox/compare/v0.9.0...v0.9.1
[0.9.0]: https://github.com/kacperpaluch/agentbox/compare/v0.8.1...v0.9.0
[0.8.1]: https://github.com/kacperpaluch/agentbox/compare/v0.8.0...v0.8.1
[0.8.0]: https://github.com/kacperpaluch/agentbox/compare/v0.7.2...v0.8.0
[0.7.2]: https://github.com/kacperpaluch/agentbox/compare/v0.7.1...v0.7.2
[0.7.1]: https://github.com/kacperpaluch/agentbox/compare/v0.7.0...v0.7.1
[0.7.0]: https://github.com/kacperpaluch/agentbox/compare/v0.6.0...v0.7.0
[0.6.0]: https://github.com/kacperpaluch/agentbox/compare/v0.5.1...v0.6.0
[0.5.1]: https://github.com/kacperpaluch/agentbox/compare/v0.5.0...v0.5.1
[0.5.0]: https://github.com/kacperpaluch/agentbox/compare/v0.4.2...v0.5.0
[0.4.2]: https://github.com/kacperpaluch/agentbox/compare/v0.4.1...v0.4.2
[0.4.1]: https://github.com/kacperpaluch/agentbox/compare/v0.4.0...v0.4.1
[0.4.0]: https://github.com/kacperpaluch/agentbox/compare/v0.3.2...v0.4.0
[0.3.2]: https://github.com/kacperpaluch/agentbox/compare/v0.3.1...v0.3.2
[0.3.1]: https://github.com/kacperpaluch/agentbox/compare/v0.3.0...v0.3.1
[0.3.0]: https://github.com/kacperpaluch/agentbox/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/kacperpaluch/agentbox/compare/v0.1.1...v0.2.0
[0.1.1]: https://github.com/kacperpaluch/agentbox/compare/v0.1.0...v0.1.1
