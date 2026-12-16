# Agentbox CLI — instrukcja

CLI korzysta z tej samej biblioteki co aplikacja. W wydaniu DMG przejdź do `Ustawienia → Wiersz poleceń (CLI)` i wybierz `Zainstaluj CLI`. Aplikacja utworzy dowiązanie `/usr/local/bin/agentbox` do binarki dołączonej do bundla, dlatego CLI będzie aktualizowane razem z aplikacją.

## Pomoc i podpowiadanie

```bash
agentbox --help                 # polecenia i grupy, po jednej linii
agentbox project --help         # polecenia grupy z opisem (to samo daje: agentbox project)
agentbox project set --help     # składnia jednego polecenia
source <(agentbox completion zsh)   # podpowiadanie w zsh — dopisz do ~/.zshrc po compinit
```

Pomoc, `--help` i podpowiadanie zsh powstają z jednej listy poleceń w kodzie, więc zawsze się zgadzają. Polecenia, które coś wypisują (`list`, `project list`, `project status`, `mcp list`, `mcp check`, `docs list`, `plugin list`, `trash list`, `analyze`, `audit`, `lint`, `git status`, `mcp backups`), przyjmują `--json` — jeden dokument JSON zamiast linii, dla skryptów i agentów. Podpowiadanie zna polecenia, podpolecenia i opcje każdego polecenia; w miejscu argumentu podpowiada pliki. Wersję pokazuje `agentbox --version` (także `agentbox version`) — działa nawet wtedy, gdy biblioteki nie da się otworzyć. Podczas pracy ze źródłami: `swift run agentbox --help` albo `.build/release/agentbox`.

## Folder biblioteki

```bash
agentbox library                      # folder i skąd się wziął
agentbox library move ~/Dropbox/Agentbox
SKILLBOX_HOME="$HOME/Documents/AgentboxData" agentbox list
```

CLI i okno czytają folder biblioteki z jednego pliku, `~/.config/agentbox/root`. `library` wypisuje używany folder oraz źródło: `~/.config/agentbox/root`, `SKILLBOX_HOME` albo `folder domyślny` (`~/Library/Application Support/Skillbox`). `library move` to `Ustawienia → Folder biblioteki`: folder z istniejącą biblioteką jest podłączany po sprawdzeniu, że da się ją odczytać, a do pustego folderu najpierw kopiowana jest bieżąca biblioteka. Wybór zapisuje się dopiero po udanej operacji; otwarte okno przełączy się po ponownym uruchomieniu.

`SKILLBOX_HOME` otwiera inną bibliotekę jednorazowo, bez zmiany zapisanego wyboru. Przy ustawionej zmiennej `library move` odmawia, bo wybrany folder i tak nie zostałby użyty w tej powłoce. `SKILLBOX_HOME` izoluje bibliotekę, ale nie katalogi użytkownika: `Ten Mac` zapisuje do prawdziwych `~/.claude/skills`, `~/.codex/skills` itd., a synchronizacja z biblioteki testowej usunęłaby z nich skille Twojej biblioteki. Dlatego przy ustawionej zmiennej synchronizacja Tego Maca — w oknie i `agentbox sync global` — odmawia przed jakimkolwiek zapisem (także wyboru); podgląd i `--dry-run` działają.

## Skille

```bash
agentbox list
agentbox new moje-notatki [--name "Moje notatki"] [--description "Zasady"] [--tags praca] [--file plik|-]
agentbox edit moje-notatki --file SKILL.md
agentbox add ./folder-skilla [--id nazwa]
agentbox add https://github.com/user/repo.git [--path skills] [--branch main] [--id nazwa]
agentbox tag nazwa-skilla seo audit
agentbox tags
agentbox tags rename stary nowy
agentbox update nazwa-skilla [--overwrite]
agentbox update --all [--dry-run] [--accept-audit]
agentbox attach nazwa-skilla ./scripts ./szablon.txt [--replace]
agentbox files nazwa-skilla
agentbox delete nazwa-skilla [inny-skill ...]
agentbox usage nazwa-skilla
agentbox adopt-library [--yes]
```

`new` tworzy skill prosto w bibliotece z podanej treści. `--file` wskazuje plik, a `--file -` czyta standardowe wejście, więc skill można podać potokiem. Bez `--file` powstaje krótki szkic do uzupełnienia. Treść zaczynająca się od bloku `---` jest zapisywana bez zmian; w pozostałych przypadkach Agentbox dopisuje nagłówek YAML z `--name` i `--description`.

`edit` zastępuje `SKILL.md` skilla treścią z `--file` (albo standardowego wejścia przy `--file -`) — to samo, co `Edytuj` w szczegółach skilla. Projekty z tym skillem od razu pokazują go jako nieaktualny. W skillu z Git zmiana zostaje przy aktualizacji: `update` scala ją ze zmianami źródła.

`attach` kopiuje pliki i foldery do skilla: folder pod swoją nazwą, plik obok `SKILL.md`, z zachowaniem uprawnień. Istniejąca nazwa jest odrzucana bez `--replace`; `SKILL.md` nie można podmienić tą drogą. `files` wypisuje pliki dodatkowe skilla: ścieżkę, rozmiar w bajtach i `x` dla pliku wykonywalnego.

`add` kopiuje lokalny skill albo importuje wszystkie znalezione `SKILL.md` z Git. Skill z dysku dostaje identyfikator z pola `name` w nagłówku `SKILL.md`; gdy go brak albo nie nadaje się na identyfikator — z nazwy folderu. `--id` ma pierwszeństwo. `tag` zastępuje listę tagów wskazanego skilla. `tags` wypisuje każdy tag z liczbą skilli, serwerów MCP i dokumentów, które go używają; `tags rename` zmienia nazwę tagu wszędzie naraz — w katalogu skilli, serwerów i dokumentów — a nazwa, która już istnieje, łączy oba tagi. `update` działa dla skilli pochodzących z Git i skilli dodanych z folderu, który nadal istnieje; skill napisany w Agentboxie nie ma skąd się aktualizować, a skill, którego folder źródłowy zniknął, zgłasza `źródło nie istnieje`. `delete` usuwa skill (albo kilka naraz, jak zaznaczenie wielu w aplikacji) z biblioteki i jego bezpośrednie przypisania do projektów — tak samo jak `Usuń` w szczegółach skilla; nie rusza katalogu źródłowego ani repozytorium. Skille znikają z folderów projektów przy kolejnej synchronizacji.

`adopt-library` wylicza foldery z `SKILL.md` leżące w `skills/` biblioteki, których nie ma w katalogu — np. skill zapisany tam bezpośrednio przez asystenta AI — a z `--yes` dodaje do katalogu wszystkie, które się do tego nadają. Identyfikatorem jest nazwa folderu; folder z niepoprawną nazwą, z polem `name` innym niż nazwa folderu albo będący dowiązaniem symbolicznym jest wypisany z powodem (`✗`) i pominięty, a polecenie kończy się wtedy kodem błędu 1.

`agentbox update --all` pyta najpierw `git ls-remote` o głowę każdego repozytorium i pomija te, które odpowiadają zapisanym rewizjom. Pozostałe pobiera (po jednym klonie na repozytorium i branch), porównuje właściwe katalogi i aktualizuje tylko te, których zawartość się zmieniła. `agentbox update <skill>` zawsze pobiera źródło i porównuje bajty, więc widzi też kopię biblioteczną zmienioną lokalnie bez nowego commitu. Lokalne skille można odświeżyć przez `agentbox update <skill>`. Przed przyjęciem zmian powstaje pełny backup. Błąd pobrania jest wypisany przy danym skillu; poprawnie przygotowane aktualizacje są zapisywane razem, z rollbackiem katalogów przy nieudanym zapisie. Jeśli któregoś skilla nie udało się zaktualizować, polecenie kończy się kodem błędu 1, więc skrypt nie weźmie częściowego przebiegu za sukces. Aktualizacja nie zmienia projektów.

Kopia w bibliotece zmieniona od ostatniej aktualizacji (`edit`, `attach`, przejęcie zmian z projektu, edycja w folderze) nie jest nadpisywana. Agentbox pobiera rewizję, z której pochodzi ta kopia, i scala obie strony plik po pliku jak `git merge`: plik zmieniony tylko po jednej stronie bierze tę stronę, plik tekstowy zmieniony po obu — łączy linie. Te same linie zmienione po obu stronach, plik binarny albo usunięcie przeciw zmianie to konflikt: skill zostaje bez zmian, a komunikat wymienia pliki. `--overwrite` bierze wtedy wersję ze źródła i porzuca zmiany z biblioteki. Bez nowego commitu w źródle zmiana w bibliotece po prostu zostaje — `update <skill> --overwrite` przywraca wersję z repozytorium.

Audyt sprawdza wersję, która ma trafić do biblioteki, zanim trafi. Krytyczne znalezisko (`✗`) zatrzymuje aktualizację tego skilla — polecenie kończy się kodem 1 i podpowiada `--accept-audit`, które przyjmuje ją mimo to. `refresh` takie skille pomija z ostrzeżeniem.

Sprawdzenie mówi też, co zmieniło się w repozytoriach poza skillami biblioteki. `+ nowy w <repozytorium>: <folder>` to skill dodany od ostatniego importu lub aktualizacji z podanym poleceniem `agentbox add … --path …`; skille, które przy imporcie pominięto, nie są nowe. `update` bez `--dry-run` zapamiętuje pokazane jako widziane. `- <skill>: repozytorium nie ma już tego folderu` to skill, który autor przeniósł albo usunął — kopia w bibliotece działa dalej; usuniesz ją `agentbox delete`. Repozytorium dodane przed 0.55.0 zaczyna być śledzone przy pierwszej aktualizacji i do tego czasu nic nie zgłasza.

`agentbox update --all --dry-run` oraz `agentbox update <skill> --dry-run` wypisują zmienione pliki, znaleziska audytu, różnice tekstowe, zmiany uprawnień i informacje o zasobach binarnych. Nic nie zapisują. Podgląd może zawierać prywatną treść plików. Uruchomienie aktualizacji osobnym poleceniem sprawdza źródła ponownie — do zatwierdzania dokładnie obejrzanej wersji w jednym przebiegu służy okno aktualizacji w GUI.

`agentbox project explain <nazwa>` wypisuje wynik wyboru Agentbox, stany i ścieżki docelowe. Obejmuje też projekty zablokowane przez konflikt: problem nie ukrywa przypisań.

`usage` odpowiada, gdzie skill faktycznie trafia: wypisuje liczbę projektów i ten Mac, a pod spodem nazwy projektów — dokładnie to, co zobaczy synchronizacja. Warto uruchomić przed `delete`.

## Używane narzędzia

```bash
agentbox tools
agentbox tools set claude,codex
agentbox tools set claude,codex --clean
agentbox tools --clean
```

`tools` pokazuje, z których klientów (`claude`, `codex`, `opencode`, `vibe`) korzystasz na tym Macu. To jedno ustawienie decyduje o wszystkich projektach i o Tym Macu — nie ma `--tools` w poleceniach projektów ani `project add-tool`. Synchronizacja pomija wyłączonych, nie zapisując ani nie usuwając ich plików. `--clean` usuwa z projektów skille i wpisy MCP wyłączonych narzędzi; folder wspólny z włączonym narzędziem i katalogi użytkownika zostają. Projekt ze zmianami zrobionymi na miejscu jest wypisany z `✗` i zostaje nietknięty, a polecenie kończy się kodem 1.

## Przypisania z biblioteki

```bash
agentbox assign skill raporty --add sklep --global off
agentbox assign mcp context7 --add sklep,blog --remove demo
agentbox assign doc zasady --add sklep --replace
agentbox assign plugin seo --add blog
agentbox assign hook formatuj --add sklep --global on
```

Dla skilla i dokumentu podaj identyfikator, dla serwera lub pluginu nazwę. `--add` i `--remove` przyjmują nazwy projektów. `--global on|off` dotyczy skilli, dokumentów i hooków. Zastąpienie innego dokumentu wymaga `--replace`. Polecenie zapisuje cały wybór razem. Pliki zmienią się po `agentbox sync project <projekt>` i, jeśli zmieniono wybór globalny, `agentbox sync global`. Do podglądu dodaj `--dry-run` do polecenia synchronizacji.

## Projekty

```bash
agentbox project list
agentbox project add sklep /pełna/ścieżka/do/sklepu
agentbox project set sklep --skills seo-audit,docx
agentbox project set sklep --gitignore on
agentbox project set sklep blog --skills styl --servers context7
agentbox project set sklep blog --add-skills styl --remove-servers context7
agentbox project set sklep --name sklep-2 --path /nowa/ścieżka
```

`project add` tworzy projekt z pustym wyborem. Klienci biorą się z `agentbox tools set`, wspólnie dla wszystkich projektów.

`project set` to edytor projektu z aplikacji. Zmienia **tylko to, co podasz**; reszta zostaje. Kilka nazw projektów w jednym poleceniu to edycja zbiorcza: ta sama zmiana trafia do każdego z nich jednym zapisem. `--name` i `--path` dotyczą jednego projektu. Opcje wyboru (te same w `project set` i `project root-add`):

| Opcja | Co ustawia |
|---|---|
| `--skills a,b` | skille wybrane wprost |
| `--servers a,b` | serwery MCP |
| `--docs a` | jeden dokument |
| `--plugins "A,B"` | pluginy Claude Code z biblioteki (po nazwie) |
| `--hooks a,b` | hooki z biblioteki (po nazwie) |

Te opcje **zastępują** daną część wyboru każdego projektu. Żeby dodać lub usunąć pojedyncze elementy i zostawić resztę — tak jak zaznaczanie i odznaczanie w `Zmień wybór…` w aplikacji — `project set` przyjmuje też `--add-skills`, `--remove-skills`, `--add-servers`, `--remove-servers`, `--add-plugins`, `--remove-plugins`, `--add-hooks` i `--remove-hooks`. Ten sam element w `--add-…` i `--remove-…` odrzuca polecenie.

Pusta wartość (`--skills ""`) czyści daną część. Nieznany skill, serwer, dokument albo plugin odrzuca całe polecenie i niczego nie zmienia. Poza wyborem `project set` przyjmuje `--name` (zmiana nazwy), `--path` (nowy folder; pliki Agentbox ze starego folderu są sprzątane, tak jak w `Nazwa i folder…`) i `--gitignore on|off`. Do zapisania zmian w plikach służy potem `agentbox sync project <nazwa>`.

```bash
agentbox project status
agentbox project adopt sklep
agentbox project adopt sklep --yes
agentbox project adopt-changes sklep
agentbox project adopt-changes sklep --yes
agentbox project unsync sklep
agentbox project remove sklep
agentbox project remove sklep --clean
agentbox project remove-missing
agentbox project remove-missing --yes
```

`project status` pokazuje jednym rzutem, które projekty odstają od biblioteki: `✓` aktualny, `●` z liczbą zmian, `✗` zablokowany przez niezarządzany katalog lub wpis, `?` brak folderu projektu. Licznik `~` obejmuje nie tylko skille z nowszą wersją w bibliotece, ale też wszystko, co zmieniło treść bez zmiany nazwy: poprawioną komendę serwera MCP, przepisany dokument i skill zmieniony wprost w folderze biblioteki. Stan porównuje zawartość plików projektu z tym, co zapisałaby synchronizacja.

`project adopt` wypisuje katalogi ze `SKILL.md`, które leżą w projekcie, nie są zarządzane przez Agentbox i nie mają odpowiednika w bibliotece. Bez `--yes` tylko je wylicza; z `--yes` kopiuje je do biblioteki jako skille lokalne.

`project adopt-changes` to druga połowa przejmowania: zarządzane skille, które zmieniły się w folderze projektu po ostatniej synchronizacji. Bez `--yes` tylko je wylicza, z `--yes` zastępuje kopie w bibliotece wersjami z projektu — po czym pozostałe projekty dostaną tę poprawkę przy swojej synchronizacji. Wypisywane są wyłącznie przypadki jednoznaczne: jeśli kopia w bibliotece też się zmieniła, jest to zwykła nieaktualność projektu. Skille z Git są oznaczone i pomijane przy `--yes`, bo `update` i tak zastąpiłby kopię biblioteczną zawartością repozytorium. Dwa projekty, które zmieniły ten sam skill inaczej, przerywają operację z nazwami obu — wybierz jeden.

`project unsync` usuwa z folderu projektu wyłącznie to, co Agentbox ma w swoich manifestach. Ręcznie dodane skille i serwery MCP zostają nietknięte; kopia do cofnięcia istnieje tylko na czas operacji.

`project remove` usuwa wpis projektu i jego przypisania MCP z Agentbox — folder projektu i jego pliki zostają bez zmian. `--clean` najpierw robi to, co `project unsync` (sprząta katalogi skilli i wpisy MCP z manifestów Agentbox), a dopiero potem usuwa projekt. Przed usunięciem Agentbox odinstalowuje z folderu projektu pluginy Claude z biblioteki, które projekt miał wybrane (`claude plugin uninstall … --scope … --yes` w jego folderze); plugin zainstalowany ręcznie zostaje. Jeśli Claude Code odmówi, projekt i tak jest usuwany, błąd jest wypisany jako `✗ projekt — powód`, a polecenie kończy się kodem 1.

`project remove-missing` to odpowiednik `Więcej → Usuń projekty bez folderu…`: bez `--yes` wypisuje projekty, których folderu nie ma na dysku (`?` w `project status`), z `--yes` usuwa je wszystkie z Agentbox jednym zapisem. Istnienie folderu jest sprawdzane w chwili usuwania, a dysk zostaje bez zmian.

### Foldery nadrzędne i nowe podfoldery

```bash
agentbox project root-add workspace ~/Projekty --skills styl --folders sklep,blog
agentbox project root-set workspace [--name praca] [--watch off]
agentbox project roots
agentbox project scan [--root workspace]
agentbox project adopt-new [--root workspace] --yes [--sync]
agentbox project ignore-new [--root workspace]
agentbox project unignore workspace
```

`project root-add` tworzy folder-grupę i projekty z wybranych podfolderów — tak samo jak `Dodaj wiele` w aplikacji. Wybór (`--skills`, …) i `--gitignore on|off` są kopiowane do **każdego** dodanego projektu; sam folder nie przechowuje ustawień. `--folders` wybiera podfoldery, które od razu stają się projektami; pominięcie tej opcji dodaje sam folder, a jego podfoldery zaproponuje `project scan`. `--no-watch` wyłącza wykrywanie nowych podfolderów.

`project roots` wypisuje foldery-grupy: ścieżkę, liczbę projektów i czy folder jest obserwowany.

`project scan` pokazuje podfoldery, które pojawiły się w obserwowanych folderach i nie są jeszcze projektami. `project adopt-new` dodaje je jako projekty z pustym wyborem — bez `--yes` tylko je wylicza, a `--sync` synchronizuje je od razu po dodaniu. `project ignore-new` zapamiętuje odmowę, więc te podfoldery nie wracają w kolejnych skanach, a `project unignore <folder>` czyści tę listę.

`project root-set` zmienia nazwę folderu i obserwowanie nowych podfolderów. Projekty zachowują własne ustawienia. `Przestań grupować` jest tylko w oknie — usuwa grupę i zostawia projekty z ich wyborem.

## Synchronizacja skilli

```bash
agentbox sync project sklep
agentbox sync project sklep --dry-run
agentbox sync project sklep --overwrite
agentbox sync all
agentbox sync global --skills seo-audit,docx
agentbox sync global --docs zasady-globalne --dry-run
agentbox sync global --no-doc
agentbox sync global --dry-run
agentbox global adopt-changes
agentbox global adopt-changes --yes
```

`sync project` i `sync all` synchronizują razem skille, MCP, dokumenty, pluginy Claude Code i hooki wybrane dla projektu, tą samą ścieżką transakcyjną co GUI: przed zapisem powstaje backup projektu, a błąd cofa zmiany. Plugin jest instalowany (`claude plugin install … --scope …` w folderze projektu), gdy projekt go nie deklaruje albo gdy deklaruje go, ale Claude Code na tym Macu go nie zainstalował (brak wpisu dla projektu w `~/.claude/plugins/installed_plugins.json`, np. po sklonowaniu repozytorium). Plugin zadeklarowany i zainstalowany nie kosztuje wywołania CLI Claude Code, a wyłączony w ustawieniach zostaje wyłączony. `sync all` pomija projekty, których folderu nie ma na dysku, i wypisuje je jako `? nazwa — brak folderu, pominięto` (to nie jest błąd). Projekt zablokowany konfliktem albo zmianą zrobioną na miejscu jest wypisany jako `✗ … zablokowany` i nic się w nim nie zapisuje; pozostałe się synchronizują. Błąd zapisu cofa projekt i zatrzymuje serię. Wynik jest podany dla każdego projektu — `✓` zsynchronizowany, `=` bez zmian, `✗` zablokowany albo cofnięty, `–` pominięty po błędzie. Jeśli którykolwiek projekt nie został zsynchronizowany (także w `--dry-run`), polecenie po wypisaniu raportu kończy się kodem 1.

Skill albo wpis MCP zmieniony w projekcie od ostatniej synchronizacji zatrzymuje `sync project` przed jakimkolwiek zapisem; `--dry-run` wypisuje takie zmiany z `!`. `project adopt-changes` przejmuje zmienione skille do biblioteki, a `sync project <nazwa> --overwrite` świadomie nadpisuje je wersją z biblioteki. Zmieniony `AGENTS.md` blokuje zawsze: przenieś zmianę do dokumentu albo usuń plik.

`sync global` zapisuje wybór skilli i dokumentu, a następnie kopiuje skille do katalogów użytkownika (`~/.claude/skills`, `~/.codex/skills`, `~/.config/opencode/skills`, `~/.vibe/skills`), a dokument do plików instrukcji użytkownika. Wywołany bez `--skills` i opcji dokumentu używa wyboru zapisanego wcześniej w aplikacji. Jeśli zapis do któregoś klienta się nie powiedzie, pozostali klienci — skille i dokumenty — wracają do stanu sprzed polecenia.

`--docs <id>` wybiera dokument dla Tego Maca, a `--no-doc` go odpina; skille zostają wtedy takie, jak były zapisane. Dokument trafia do `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, `~/.config/opencode/AGENTS.md` i `~/.vibe/AGENTS.md` używanych narzędzi, a wiersz `<narzędzie> dokument:` mówi, co się z nim stanie: `+id` (dodany), `~id` (nowa treść), `-id` (usunięty) albo `bez zmian`.

`--dry-run` pokazuje planowane zmiany bez zapisu — również bez zapisu wyboru podanego w `--skills` i `--docs`. Skill zmieniony wprost w katalogu użytkownika dostaje osobny wiersz `! <narzędzie>: <skill> zmieniony w …`, bo synchronizacja by go nadpisała. Klient, którego kopie już odpowiadają bibliotece, nie jest przepisywany.

`global adopt-changes` to `project adopt-changes` dla Tego Maca: bez `--yes` wypisuje zarządzane skille zmienione w katalogach użytkownika od ostatniej synchronizacji, z `--yes` zastępuje nimi kopie w bibliotece. Skille z Git są oznaczone i pomijane.

Synchronizacja zatrzymuje się, jeśli w katalogu docelowym istnieje katalog skilla o tej samej nazwie, którego Agentbox nie ma w swoim manifeście. Ręcznie napisany skill nie zostanie nadpisany — usuń go lub zmień nazwę, jeśli ma go zastąpić wersja z biblioteki.

## Pełny workflow

```bash
agentbox refresh
```

`refresh` wykonuje kolejno: przygotowanie aktualizacji skilli Git, pełny backup **przed** przyjęciem sprawdzonych wersji oraz transakcyjną synchronizację skilli, MCP, dokumentów i pluginów we wszystkich projektach, a na końcu aktualizację zainstalowanych pluginów Claude (jak `agentbox plugin update`). Nieudane sprawdzenie repozytorium zatrzymuje ten pełny workflow przed aktualizacją; `refresh` wypisuje wtedy każdy skill, którego nie udało się sprawdzić, z powodem (np. folder przeniesiony przez autora repozytorium) i kończy się kodem 1. Projekt zablokowany jest pomijany i wymieniony w podsumowaniu, a polecenie kończy się wtedy kodem 1. Błąd zapisu zatrzymuje serię; projekt, który go zgłosił, korzysta z rollbacku, a projekty zakończone wcześniej pozostają zsynchronizowane.

Przebieg kończy blok `PODSUMOWANIE` z bilansem całości:

```text
────────────────────────────────────────────────────
PODSUMOWANIE
  Skille          zaktualizowano 1: docx
  Backup lokalny  2026-08-26T06-24-18.361Z-2EA9FA54
  Projekty        4 — ✓ 1 zsynchronizowano, = 1 bez zmian, ✗ 1 cofnięto, – 1 pominięto
  Wymaga uwagi:
    ✗ gamma — niezarządzany katalog .claude/skills/docx
    – delta — nie próbowano po błędzie
```

Sekcja `Wymaga uwagi` pojawia się tylko wtedy, gdy któryś projekt został cofnięty. Wtedy `refresh`, podobnie jak `sync all`, po wypisaniu całego podsumowania kończy się kodem 1, żeby automatyzacja nie uznała niepełnego przebiegu za udany.

## MCP

Polecenie `agentbox mcp env` zapisuje plik w katalogu użytkownika, dlatego odmawia zapisu przy ustawionym `SKILLBOX_HOME`.

```bash
agentbox mcp list

agentbox mcp server add context7 \
  --command npx \
  --args=-y,@upstash/context7-mcp \
  --env TOKEN=TOKEN \
  --tags seo,docs

agentbox mcp server add docsearch \
  --url https://mcp.example.com/mcp \
  --headers Authorization=DOCSEARCH_TOKEN \
  --tags seo

agentbox project set sklep --servers context7
agentbox mcp preview sklep
agentbox mcp sync sklep
agentbox mcp usage context7
agentbox mcp server disable context7
agentbox mcp server enable context7
agentbox mcp server tag context7 seo docs
agentbox mcp server duplicate context7 context7-praca
agentbox mcp server remove docsearch

agentbox mcp import ~/Downloads/mcp.json [--servers context7,github]
agentbox mcp import ~/Downloads/mcp.json --yes
agentbox mcp export > wszystkie.json
agentbox mcp export context7 > context7.json
agentbox mcp server edit context7 --file context7.json [--name context7-nowy]
```

```bash
agentbox mcp check [--live] [--accept-tools] [--json]
agentbox mcp env <serwer> <klucz> [--var NAZWA]
agentbox mcp backups [projekt] [--json]
agentbox mcp restore <id>
```

`mcp check` sprawdza każdy serwer bez uruchamiania go: zmienne, do których się odwołuje, program w PATH, adres (także klucz w parametrze zapytania), przypisania i to, czy projekty są zsynchronizowane; błąd kończy polecenie kodem 1. `--live` dodatkowo uruchamia każdy włączony serwer STDIO i łączy się z każdym serwerem HTTP (`initialize`, `tools/list`, do 30 s na serwer), podaje liczbę narzędzi i tokeny ich definicji, które klient ładuje w każdej sesji. Pierwsza odpowiedź serwera jest zapamiętywana w `mcp-tools.json` w bibliotece (poza Gitem); kolejne są z nią porównywane, a dodane, usunięte i zmienione narzędzia (`+`, `-`, `~`) dają ostrzeżenie — serwer, który po cichu zmienia opis narzędzia, przestaje przechodzić niezauważony. `--accept-tools` zapisuje obecny stan jako nowy punkt odniesienia. Serwer, który wymaga logowania OAuth, i serwer SSE są zgłaszane jako błąd sprawdzenia na żywo — logowanie przeprowadza klient. `mcp env` przenosi wskazaną przez ciebie wartość zmiennej albo nagłówka z `mcp.json` do `~/.config/agentbox/mcp.env` (0600) — projekty dostają `${NAZWA}` — i wypisuje linię do dopisania w `~/.zshenv`. `mcp backups` i `mcp restore` to kopie plików MCP projektów sprzed każdej zmiany (20 na plik); po przywróceniu kolejna synchronizacja traktuje wpisy jako zmienione w projekcie. `mcp list --json` podaje nazwy zmiennych i nagłówków, nigdy wartości.

Serwery projektu wybiera `project set <projekt> --servers …` (albo `--add-servers`, `--remove-servers`). `mcp sync` zatrzymuje się na wpisach zmienionych w projekcie, jak `sync project`. Wartości `--env` i `--headers` w `server add` są odwołaniami do zmiennych systemowych (`TOKEN=TOKEN` znaczy „weź zmienną `TOKEN`”). `mcp preview` wypisuje pliki tak, jak zostaną zapisane — łącznie z tokenami zapisanymi jako wartości lokalne — i zaczyna od ostrzeżenia o tym.

`mcp import` to `Dodaj serwer → Wklej JSON…`: czyta JSON w formacie `mcpServers` (albo definicję jednego serwera) z pliku lub ze standardowego wejścia (`-`). Bez `--yes` wypisuje znalezione serwery i to, czy zastąpią istniejące; z `--yes` je zapisuje. `--servers` zawęża import do wybranych nazw; nazwa, której nie ma w pliku, przerywa import. Serwer o istniejącej nazwie jest zastępowany, ale zachowuje swoje tagi i włączenie. Wartość `${VAR}` staje się odwołaniem do zmiennej systemowej, każda inna — wartością lokalną w `mcp.json`.

`mcp export` wypisuje cały `mcpServers` (albo jeden serwer) jako czysty JSON, gotowy do zapisania w pliku i ponownego importu. **Wartości są wypisane wprost, łącznie z tokenami** — nie wklejaj tego w publiczne miejsca. `mcp server edit --file` przyjmuje JSON jednego serwera w tym samym kształcie co `mcp export <serwer>` i w całości zastępuje jego `command`/`args`/`url`/`env`/`headers`; tagi i włączenie zostają. To odpowiednik widoku JSON w edytorze serwera.

`server disable`/`server enable` to przełącznik `Włączony` w edytorze serwera: wyłączony serwer zostaje w bibliotece, ale synchronizacja go nie zapisuje (uruchom potem `agentbox sync all`). `server tag` zastępuje tagi serwera, `server duplicate` tworzy niezależną kopię pod nową nazwą, a `mcp usage` mówi, gdzie serwer faktycznie trafia — jak `agentbox usage` dla skilli.

`mcp server remove` przyjmuje jedną albo kilka nazw i usuwa serwery z biblioteki i jego bezpośrednie przypisania do projektów — tak samo jak `Usuń` przy serwerze w aplikacji.

## Dokumenty

```bash
agentbox docs list
agentbox docs show standard > standard.md
agentbox docs new standard --tags backend --file agents.md
agentbox docs edit standard [--name "Standard"] [--file agents.md|-]
agentbox docs tag standard backend web
agentbox docs usage standard
agentbox project set sklep --docs standard
agentbox docs preview sklep
agentbox docs sync sklep
agentbox docs delete standard
```

`docs show` wypisuje samą treść dokumentu, gotową do poprawienia i zapisania przez `docs edit --file`. `docs edit` zmienia nazwę wyświetlaną (`--name`) i/lub treść (`--file`) dokumentu — jak edytor dokumentu w aplikacji; projekty z tym dokumentem od razu pokazują go jako nieaktualny. `docs usage` mówi, gdzie dokument faktycznie trafia. `docs delete` przyjmuje jeden albo kilka identyfikatorów.

Dokument projektu wybiera `project set <projekt> --docs …`, a `--docs ""` go odpina; nieznany identyfikator niczego nie zmienia. `AGENTS.md` zmieniony w projekcie od ostatniej synchronizacji zatrzymuje `docs sync` i `sync project`: przenieś zmianę do dokumentu w bibliotece albo usuń plik. Projekt może mieć jeden dokument; podanie dwóch jest odrzucane.

Zsynchronizowany dokument ląduje jako `AGENTS.md` w katalogu głównym projektu. `CLAUDE.md` nie powstaje — Claude Code od 2.1.277 czyta `AGENTS.md` sam (wyjątki opisuje [instrukcja użytkownika](USER_GUIDE.md#wybór-dokumentu-w-projekcie)).

## Pluginy Claude Code

```bash
agentbox plugin list
agentbox plugin add "Claude SEO" claude-seo@agricidaniel-claude-seo --marketplace AgriciDaniel/claude-seo
agentbox plugin add "Tylko tu" narzedzie@vendor --scope local
agentbox plugin set "Claude SEO" [--name x] [--plugin p@m] [--marketplace źródło] [--scope project|local]
agentbox project set sklep --plugins "Claude SEO,Miodkuj"
agentbox plugin remove "Claude SEO"
agentbox plugin update ["Claude SEO"…]
```

`plugin list` wypisuje definicje z biblioteki: nazwę, identyfikator `plugin@marketplace`, źródło marketplace, zakres i to, gdzie definicja jest wybrana — z tym samym liczeniem co `agentbox usage`.

`plugin add` zapisuje definicję w bibliotece. Pierwszy argument to nazwa własna, którą potem podajesz w `project set --plugins`, drugi to identyfikator, którego użyje Claude Code. `--marketplace` wskazuje źródło (repozytorium GitHub albo URL) i jest opcjonalne dla pluginu z już dodanego marketplace'u. `--scope project` (domyślnie) zapisuje wybór w `.claude/settings.json`, czyli wspólnie z zespołem; `--scope local` — w `.claude/settings.local.json`, czyli tylko na tym Macu.

Pluginy projektu wybiera `project set <projekt> --plugins …`; pusta lista czyści wybór. Sam wybór niczego nie instaluje: robi to dopiero `agentbox sync project <nazwa>` albo `refresh`, i tylko dla pluginu, którego projekt nie deklaruje albo którego Claude Code na tym Macu nie zainstalował. Plugin odznaczony w projekcie (`--remove-plugins`, `--plugins` bez niego) ta sama synchronizacja odinstalowuje (`claude plugin uninstall … --scope … --yes` w folderze projektu). Agentbox pamięta, co wybrała ostatnia synchronizacja, w `.skillbox/plugins-manifest.json` projektu, więc nie rusza pluginów zainstalowanych ręcznie.

`plugin set` zmienia istniejącą definicję (to, czego nie podasz, zostaje). `plugin remove` (jedna albo kilka nazw) usuwa definicje z biblioteki i z wyboru wszystkich projektów, podając przy tym, kogo dotyczyła. Przedtem odinstalowuje je z projektów, które je wybrały i których folder istnieje; błąd odinstalowania jest wypisany jako `✗ projekt — powód` (kod 1), a definicja i tak znika. Ręczną instalacją i usuwaniem pluginów zarządza samo Claude Code (`/plugin`); lista zainstalowanych pluginów projektu jest widoczna diagnostycznie w zakładce `Przegląd` inspektora.

`plugin update` aktualizuje zainstalowane kopie pluginów z biblioteki we wszystkich projektach, które je wybrały (bez nazw — wszystkie): najpierw odświeża ich marketplace (`claude plugin marketplace update`), potem w folderze każdego projektu uruchamia `claude plugin update <plugin@marketplace> --scope …`. Wypisuje odpowiedź Claude Code dla każdej kopii. Pierwszy błąd zatrzymuje serię, a ustawienia `.claude/settings*.json` projektu, którego dotyczył, wracają do stanu sprzed niego; to, co już zaktualizowano, zostaje. Nowa wersja działa po ponownym uruchomieniu Claude Code. Synchronizacja tylko instaluje brakujące pluginy — aktualizuje je `plugin update` albo `refresh`.

## Hooki

```bash
agentbox hook list [--json]
agentbox hook events
agentbox hook add formatuj --event PostToolUse --matcher "Edit|Write" --command "swift-format -i ." --timeout 30
agentbox hook add koniec --event Stop --command "say gotowe" --tools claude
agentbox hook set formatuj [--name x] [--event Zdarzenie] [--command CMD] [--matcher wzorzec] [--timeout s] [--tools claude,codex]
agentbox hook usage formatuj
agentbox hook check [--json]
agentbox hook remove formatuj
agentbox project set sklep --add-hooks formatuj
agentbox sync global --hooks koniec
```

`hook add` zapisuje hook w bibliotece. Bez `--tools` hook trafia do Claude Code i Codex. Zdarzenie musi znać każdy wybrany klient, a `hook events` wypisuje zdarzenia z klientami, którzy je znają. `hook set` zmienia tylko podane pola. Pusta wartość `--matcher ""` albo `--timeout ""` czyści pole. `hook list` wypisuje każdy hook z zdarzeniem, klientami i miejscami, w których jest wybrany, a pod nim komendę.

Hooki projektu wybiera `project set --hooks|--add-hooks|--remove-hooks`, a Tego Maca `sync global --hooks` albo `assign hook <nazwa> --global on`. `sync project` zapisuje je do `.claude/settings.local.json` i `.codex/hooks.json`, a `sync global` do `~/.claude/settings.json` i `~/.codex/hooks.json`. Wiersz `claude hooki: +1 ~0 -0 → plik` w wyniku mówi, ile hooków dodano, zmieniono i usunięto. Hook zmieniony ręcznie w projekcie zatrzymuje `sync project`, dopóki nie dodasz `--overwrite`. `sync global --dry-run` oznacza taki hook znakiem `!`. `hook remove` usuwa hooki z biblioteki i ze wszystkich wyborów, a z plików klientów usuwa je następna synchronizacja. `hook check` sprawdza, czy program każdego hooka istnieje. Komendy w `PATH` szuka tak jak `mcp check`, a ścieżkę bezwzględną sprawdza wprost. Ścieżkę względną albo zaczynającą się od `$CLAUDE_PROJECT_DIR` sprawdza w każdym projekcie, który wybrał hook. Polecenia niczego nie uruchamia. Wynik `✓`, `!` albo `✗` dostaje każdy hook, a błąd kończy polecenie kodem 1. Polecenia powłoki (`echo`, `cd`) i programów podanych przez inną zmienną nie da się sprawdzić bez uruchamiania, więc są pomijane. Szczegóły są w instrukcji użytkownika, w części „Hooki”.

## Kopie zapasowe

```bash
agentbox backup list
agentbox backup create [--name "przed porządkami"]
agentbox backup restore <nazwa> [--yes]
agentbox backup delete <nazwa>
agentbox snapshot list
agentbox snapshot restore <nazwa> [--yes]
```

`backup` to `Ustawienia → Backup i odzyskiwanie → Pełny backup`. Pełny backup zawiera skille, projekty, konfigurację MCP oraz wszystkie zapisane wartości; `agentbox refresh` i aktualizacja skilli tworzą go same. Kopia z `--name` nie jest wypychana przez codzienne automatyczne (zostaje 14 nazwanych). `backup list` wypisuje identyfikator kopii (ten podaje się w `restore` i `delete`), jej nazwę, datę i wersję, która ją utworzyła, a kopię, której nie da się odczytać, oznacza `✗` z powodem. `backup restore` zastępuje całą bibliotekę zawartością kopii, dlatego bez `--yes` tylko o tym informuje.

`snapshot` to snapshoty biblioteki — automatyczne kopie plików z metadanymi (`catalog.json`, `projects.local.json`, `selections.json`, `mcp.json`, `docs.json`) robione przed każdą ich zmianą. `snapshot restore` przywraca te pliki z wybranego snapshotu (najpierw zapisując snapshot bieżącego stanu); katalog `skills/` się nie zmienia. Bez `--yes` tylko informuje.

Kopie nie są szyfrowane i nie opuszczają tego Maca — chroń folder biblioteki jak plik z hasłami.

## Kosz

```bash
agentbox trash list [--json]
agentbox trash restore <skill>
agentbox trash empty [--yes]
```

`delete` przenosi skill do kosza na 7 dni. `trash restore` przywraca folder i wpis w katalogu (nazwa, tagi, źródło), bez przypisań do projektów; odmawia, gdy biblioteka ma już skill o tej nazwie. `trash empty` bez `--yes` tylko informuje.

## Analiza i audyt

```bash
agentbox analyze [projekt] [--days 30] [--json]
agentbox audit [skill...] [--json]
agentbox lint [skill...] [--json]
```

`analyze` wypisuje dla każdego projektu i Tego Maca przypisane skille, ich koszt w tokenach (opis ładowany w każdej sesji) i użycie z ostatnich dni, a na końcu nieużywane skille biblioteki. Użycie pochodzi z logów Claude Code (`~/.claude/projects`: wywołanie skilla albo `/skill`) i Codexa (`~/.codex/sessions`: odczyt `…/<skill>/SKILL.md`). Kolumna `lista Claude Code` to znaki, które Claude Code pokazuje modelowi jako listę skilli w sesji w tym miejscu — skille Tego Maca i projektu, nazwa i opis, każdy opis do 1536 znaków — wobec jego budżetu: `skillListingBudgetFraction` z `~/.claude/settings.json` (domyślnie 1% okna kontekstu), liczony przy oknie 200K i czterech znakach na token. Ponad budżetem Claude Code odbiera opisy najrzadziej używanym skillom; `analyze` to zaznacza.

`audit` szuka w skillach groźnych wzorców; znalezisko krytyczne kończy polecenie kodem 1. `add` z Git dopisuje wynik audytu sam, a `update` sprawdza nową wersję przed przyjęciem.

`lint` sprawdza jakość `SKILL.md`: brak `name` albo `description`, pusta treść (błędy, kod 1), opis krótszy niż 50 znaków, dłuższy niż 1024 albo ucinany przez Claude Code (ponad 1536 znaków z `when_to_use`), opis bez frazy „kiedy użyć” („Use when…”, „Użyj, gdy…”), treść ponad 500 linii albo ok. 5000 tokenów, ukryte pliki w folderze skilla (ostrzeżenia).

## Porządki w konfiguracji klientów

```bash
agentbox doctor [--json]
agentbox doctor --fix
```

`doctor` niczego nie zmienia: wypisuje pozostałości w konfiguracji Claude Code, Codexa i OpenCode na tym Macu, niezależnie od biblioteki Agentbox. Pokazuje:

- projekty w `~/.claude.json` i w `~/.codex/config.toml` (`[projects."…"]`), których folderu już nie ma;
- pluginy Claude zainstalowane dla folderu, którego już nie ma — `claude plugin uninstall --scope project` musi działać w tym folderze, więc Claude Code nie może ich już odinstalować;
- marketplace'y z `~/.claude/plugins/known_marketplaces.json`, z których nie pochodzi żaden zainstalowany plugin (bez `claude-plugins-official`, który Claude Code dodaje sam);
- foldery `~/.claude/plugins/data/…` pluginów, których nie ma;
- stare kopie plików (`*.bak*`, `*.ccr-*`) w `~/.claude`, `~/.claude/plugins`, `~/.codex`, `~/.config/opencode` i `~/.claude.json.*`.

`--fix` usuwa tylko to, co potrafi usunąć sam Claude Code: projekty bez folderu (`claude purge <ścieżka> --yes` — usuwa też ich transkrypcje i historię, bez możliwości przywrócenia) i nieużywane marketplace'y (`claude plugin marketplace remove`). Projekt na `/Volumes/…` jest pomijany, bo odłączony dysk wygląda jak usunięty folder. Resztę listy usuwasz sam: Codex nie ma polecenia do swoich wpisów, a o kopiach plików i danych pluginów decydujesz ty. Błąd jednego elementu nie zatrzymuje pozostałych; polecenie kończy się wtedy kodem 1. Z biblioteką otwartą przez `SKILLBOX_HOME` `--fix` odmawia, bo zmienia prawdziwe katalogi użytkownika.

## Git biblioteki

```bash
agentbox git init [adres]
agentbox git push [--message "opis"]
agentbox git pull
agentbox git status [--json]
```

Do repozytorium trafiają tylko `skills/`, `catalog.json` i `docs.json`; `mcp.json`, projekty, wybory, backupy i kosz zostają na tym Macu. `pull` odmawia przy niezapisanych zmianach, robi snapshot i cofa się, gdy pobrana biblioteka jest nieczytelna. Po `pull` uruchom `agentbox sync all --dry-run`.

## Wbudowany skill

```bash
agentbox builtin-skill [--replace]
```

Dodaje do biblioteki skill `agentbox` do zarządzania Agentboxem z rozmowy albo odświeża jego wcześniejszą wersję. Własnego skilla o tej nazwie nie nadpisze bez `--replace`.

## Eksport i import

```bash
agentbox export <plik.zip> --all
agentbox export <plik.zip> [--skills a,b] [--servers a,b] [--docs a,b] [--plugins a,b] [--hooks a,b]
agentbox import <plik.zip> [--skills a,b] [--servers a,b] [--docs a,b] [--plugins a,b] [--hooks a,b] [--replace] [--dry-run]
```

To samo co `Ustawienia → Backup i odzyskiwanie → Eksport i import`. `export` zapisuje wskazane elementy do jednego pliku; trzeba je wymienić albo podać `--all`, bo plik zawiera wartości MCP (także tokeny) zwykłym tekstem. Istniejącego pliku nie nadpisuje. `import` bez opcji wyboru bierze wszystko z pliku. Elementy, które biblioteka już ma, pomija (`= … pominięto`), chyba że podasz `--replace` (`~ … zastąpiony`); nowe oznacza `+`. `--dry-run` tylko wypisuje plan. Nazwa, której nie ma w bibliotece albo w pliku, przerywa polecenie bez zapisu.

## Czego CLI nie ma

Kilka rzeczy jest wyłącznie w aplikacji:

- **podgląd różnicy pliku przy synchronizacji** — `--dry-run` wypisuje, ile wpisów się zmieni; porównanie linia po linii pokazuje okno podglądu synchronizacji;
- **zapis wyboru Tego Maca bez synchronizacji** — `sync global` z opcjami zapisuje wybór i od razu synchronizuje (albo z `--dry-run` niczego nie zapisuje);
- **ustawienia aktualizacji aplikacji i instalacja CLI** oraz **obserwacja folderu biblioteki** — dotyczą okna aplikacji, nie procesu jednorazowego.

## Kody zakończenia i błędy

Powodzenie kończy proces kodem `0`. Błąd jest wypisywany na standardowe wyjście błędów i kończy proces kodem `1`, dzięki czemu CLI może być używane w skryptach. Błąd użycia — nieznana komenda, brak podkomendy albo brak wymaganych argumentów — wypisuje składnię na standardowe wyjście błędów i kończy proces kodem `2`. `agentbox`, `agentbox help` i `--help` to zwykła pomoc z kodem `0`.

`--file -` czyta treść ze standardowego wejścia; dane, które nie są tekstem UTF-8, są odrzucane zamiast tworzyć pusty skill lub dokument. Nieczytelny plik `~/.config/agentbox/root` jest błędem — CLI nie przełącza się wtedy po cichu na domyślną bibliotekę.
