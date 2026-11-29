# Agentbox CLI — instrukcja

CLI korzysta z tej samej biblioteki co aplikacja. W wydaniu DMG przejdź do `Ustawienia → Wiersz poleceń (CLI)` i wybierz `Zainstaluj CLI`. Aplikacja utworzy dowiązanie `/usr/local/bin/agentbox` do binarki dołączonej do bundla, dlatego CLI będzie aktualizowane razem z aplikacją.

## Pomoc i podpowiadanie

```bash
agentbox --help                 # polecenia i grupy, po jednej linii
agentbox project --help         # polecenia grupy z opisem (to samo daje: agentbox project)
agentbox project set --help     # składnia jednego polecenia
source <(agentbox completion zsh)   # podpowiadanie w zsh — dopisz do ~/.zshrc po compinit
```

Pomoc, `--help` i podpowiadanie zsh powstają z jednej listy poleceń w kodzie, więc zawsze się zgadzają. Podpowiadanie zna polecenia, podpolecenia i opcje każdego polecenia; w miejscu argumentu podpowiada pliki. Wersję pokazuje `agentbox --version` (także `agentbox version`) — działa nawet wtedy, gdy biblioteki nie da się otworzyć. Podczas pracy ze źródłami: `swift run agentbox --help` albo `.build/release/agentbox`.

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
agentbox update nazwa-skilla
agentbox update --all
agentbox attach nazwa-skilla ./scripts ./szablon.txt [--replace]
agentbox files nazwa-skilla
agentbox delete nazwa-skilla [inny-skill ...]
agentbox usage nazwa-skilla
agentbox adopt-library [--yes]
```

`new` tworzy skill prosto w bibliotece z podanej treści. `--file` wskazuje plik, a `--file -` czyta standardowe wejście, więc skill można podać potokiem. Bez `--file` powstaje krótki szkic do uzupełnienia. Treść zaczynająca się od bloku `---` jest zapisywana bez zmian; w pozostałych przypadkach Agentbox dopisuje nagłówek YAML z `--name` i `--description`.

`edit` zastępuje `SKILL.md` skilla lokalnego treścią z `--file` (albo standardowego wejścia przy `--file -`) — to samo, co `Edytuj` w szczegółach skilla. Projekty z tym skillem od razu pokazują go jako nieaktualny. Skilla z Git nie da się tak edytować, bo `update` i tak zastąpiłby zmianę zawartością repozytorium.

`attach` kopiuje pliki i foldery do skilla lokalnego: folder pod swoją nazwą, plik obok `SKILL.md`, z zachowaniem uprawnień. Istniejąca nazwa jest odrzucana bez `--replace`; `SKILL.md` nie można podmienić tą drogą. `files` wypisuje pliki dodatkowe skilla: ścieżkę, rozmiar w bajtach i `x` dla pliku wykonywalnego.

`add` kopiuje lokalny skill albo importuje wszystkie znalezione `SKILL.md` z Git. Skill z dysku dostaje identyfikator z pola `name` w nagłówku `SKILL.md`; gdy go brak albo nie nadaje się na identyfikator — z nazwy folderu. `--id` ma pierwszeństwo. `tag` zastępuje listę tagów wskazanego skilla. `tags` wypisuje każdy tag z liczbą skilli, serwerów MCP, dokumentów i miejsc, które go używają; `tags rename` zmienia nazwę tagu wszędzie naraz — także w wyborach projektów, folderów i Tego Maca — a nazwa, która już istnieje, łączy oba tagi. `update` działa dla skilli pochodzących z Git. `delete` usuwa skill (albo kilka naraz, jak zaznaczenie wielu w aplikacji) z biblioteki i jego bezpośrednie przypisania do projektów — tak samo jak `Usuń` w szczegółach skilla; nie rusza katalogu źródłowego ani repozytorium. Skille znikają z folderów projektów przy kolejnej synchronizacji.

`adopt-library` wylicza foldery z `SKILL.md` leżące w `skills/` biblioteki, których nie ma w katalogu — np. skill zapisany tam bezpośrednio przez asystenta AI — a z `--yes` dodaje do katalogu wszystkie, które się do tego nadają. Identyfikatorem jest nazwa folderu; folder z niepoprawną nazwą, z polem `name` innym niż nazwa folderu albo będący dowiązaniem symbolicznym jest wypisany z powodem (`✗`) i pominięty, a polecenie kończy się wtedy kodem błędu 1.

`agentbox update --all` pyta najpierw `git ls-remote` o głowę każdego repozytorium i pomija te, które odpowiadają zapisanym rewizjom. Pozostałe pobiera (po jednym klonie na repozytorium i branch), porównuje właściwe katalogi i aktualizuje tylko te, których zawartość się zmieniła. `agentbox update <skill>` zawsze pobiera źródło i porównuje bajty, więc widzi też kopię biblioteczną zmienioną lokalnie bez nowego commitu. Lokalne skille można odświeżyć przez `agentbox update <skill>`. Przed przyjęciem zmian powstaje pełny backup. Błąd pobrania jest wypisany przy danym skillu; poprawnie przygotowane aktualizacje są zapisywane razem, z rollbackiem katalogów przy nieudanym zapisie. Jeśli któregoś skilla nie udało się zaktualizować, polecenie kończy się kodem błędu 1, więc skrypt nie weźmie częściowego przebiegu za sukces. Aktualizacja nie zmienia projektów.

`agentbox update --all --dry-run` oraz `agentbox update <skill> --dry-run` wypisują zmienione pliki, różnice tekstowe, zmiany uprawnień i informacje o zasobach binarnych. Nic nie zapisują. Podgląd może zawierać prywatną treść plików. Uruchomienie aktualizacji osobnym poleceniem sprawdza źródła ponownie — do zatwierdzania dokładnie obejrzanej wersji w jednym przebiegu służy okno aktualizacji w GUI.

`agentbox project explain <nazwa>` wypisuje wynik wyboru Agentbox, pochodzenie przypisań, wykluczenia, stany i ścieżki docelowe. Obejmuje też projekty zablokowane przez konflikt: problem nie ukrywa przypisań.

`usage` odpowiada, gdzie skill faktycznie trafia: wypisuje liczbę projektów, foldery nadrzędne i ten Mac, a pod spodem nazwy projektów. Liczone są także projekty, które biorą skill przez tag albo przez folder nadrzędny, i pomijane te, które go wykluczają — czyli dokładnie to, co zobaczy synchronizacja. Warto uruchomić przed `delete`.

## Używane narzędzia

```bash
agentbox tools
agentbox tools set claude,codex
```

```bash
agentbox project add-tool vibe
```

`project add-tool` dodaje klienta do wszystkich folderów nadrzędnych i projektów z własnymi ustawieniami; projekty podążające za folderem dostają go przez folder. Nic nie jest synchronizowane — sprawdź `agentbox sync all --dry-run` i zsynchronizuj.

`tools` pokazuje, z których klientów (`claude`, `codex`, `opencode`, `vibe`) korzystasz na tym Macu. Synchronizacja pomija wyłączonych, nie zapisując ani nie usuwając ich plików. Bez `--tools` polecenia `project add`, `project root-add` i `sync global` biorą włączonych klientów; podanie w `--tools` wyłączonego albo nieznanego klienta kończy się błędem.

## Projekty

```bash
agentbox project list
agentbox project add sklep /pełna/ścieżka/do/sklepu --tools claude,codex,opencode [--defaults]
agentbox project set sklep --skills seo-audit,docx --tags seo
agentbox project set sklep --tools claude,codex --exclude docx --gitignore on
agentbox project set sklep --name sklep-2 --path /nowa/ścieżka
agentbox project defaults
agentbox project defaults --tools claude --tags styl --servers context7
```

`project add` bez `--defaults` tworzy projekt z pustym wyborem i narzędziami z `--tools`. Z `--defaults` startuje z domyślnych ustawień nowych projektów — tak jak `Domyślne ustawienia` w oknie dodawania; `--tools` podane obok zastępuje narzędzia z szablonu.

`project set` to edytor projektu z aplikacji. Zmienia **tylko to, co podasz**; reszta zostaje. Opcje wyboru (te same w `project set`, `project root-set` i `project defaults`):

| Opcja | Co ustawia |
|---|---|
| `--tools claude,codex` | narzędzia (co najmniej jedno) |
| `--skills a,b` | skille wybrane wprost; skill podany tu przestaje być wykluczony |
| `--tags x,y` | tagi skilli |
| `--exclude a,b` | skille wykluczone, mimo że pasuje do nich tag |
| `--servers a,b` / `--server-tags x` | serwery MCP i ich tagi |
| `--docs a,b` / `--doc-tags x` | dokumenty i ich tagi |
| `--plugins "A,B"` | pluginy Claude Code z biblioteki (po nazwie) |

Pusta wartość (`--skills ""`) czyści daną część. Nieznany skill, serwer, dokument albo plugin odrzuca całe polecenie i niczego nie zmienia. Poza wyborem `project set` przyjmuje `--name` (zmiana nazwy), `--path` (nowy folder; pliki Agentbox ze starego folderu są sprzątane, tak jak w `Nazwa i folder…`) i `--gitignore on|off`. Do zapisania zmian w plikach służy potem `agentbox sync project <nazwa>`.

`project defaults` bez opcji wypisuje domyślne ustawienia nowych projektów, a z opcjami je zmienia. Istniejące projekty zostają bez zmian — to tylko szablon dla następnych.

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

`project remove` usuwa wpis projektu i jego przypisania MCP z Agentbox — folder projektu i jego pliki zostają bez zmian. `--clean` najpierw robi to, co `project unsync` (sprząta katalogi skilli i wpisy MCP z manifestów Agentbox), a dopiero potem usuwa projekt.

`project remove-missing` to odpowiednik `Więcej → Usuń projekty bez folderu…`: bez `--yes` wypisuje projekty, których folderu nie ma na dysku (`?` w `project status`), z `--yes` usuwa je wszystkie z Agentbox jednym zapisem. Istnienie folderu jest sprawdzane w chwili usuwania, a dysk zostaje bez zmian.

### Foldery nadrzędne i nowe podfoldery

```bash
agentbox project root-add workspace ~/Projekty --tools claude --skills styl --folders sklep,blog
agentbox project root-adopt workspace ~/Projekty --skills styl [--keep-own blog]
agentbox project root-set workspace --skills styl,seo --tools claude,codex [--name praca] [--watch off] [--gitignore on]
agentbox project root-remove workspace
agentbox project own sklep
agentbox project follow sklep blog [--yes]
agentbox project roots
agentbox project scan [--root workspace]
agentbox project adopt-new [--root workspace] --yes [--sync]
agentbox project ignore-new [--root workspace]
agentbox project unignore workspace
```

`project root-add` tworzy folder nadrzędny z ustawieniami wspólnymi dla jego podfolderów — tak samo jak `Dodaj wiele` w aplikacji. `--folders` wybiera podfoldery, które od razu stają się projektami; pominięcie tej opcji dodaje sam folder, a jego podfoldery zaproponuje `project scan`. `--no-watch` wyłącza wykrywanie nowych podfolderów, a `--gitignore` włącza dopisywanie plików MCP do `.gitignore` projektów.

`project root-adopt` robi to samo dla folderu, którego projekty są już w Agentbox: wszystkie przechodzą na wspólne ustawienia, a `--keep-own` wymienia te, które mają zachować własne. Bez `--tools` folder dostaje sumę narzędzi swoich projektów.

`project roots` wypisuje foldery nadrzędne dodane w aplikacji przez `Dodaj wiele`: ścieżkę, liczbę projektów, czy folder jest obserwowany i jego narzędzia.

`project scan` pokazuje podfoldery, które pojawiły się w obserwowanych folderach i nie są jeszcze projektami. `project adopt-new` dodaje je jako projekty korzystające z ustawień folderu — bez `--yes` tylko je wylicza, a `--sync` synchronizuje je od razu po dodaniu. `project ignore-new` zapamiętuje odmowę, więc te podfoldery nie wracają w kolejnych skanach, a `project unignore <folder>` czyści tę listę.

`project root-set` to `Ustawienia folderu…`: zmienia wspólne ustawienia folderu (opcje wyboru z tabeli powyżej oraz `--name`, `--gitignore on|off`, `--watch on|off`). Zmiana dotyczy każdego projektu, który korzysta z ustawień folderu; projekty z własnymi zostają bez zmian. `project root-remove` to `Usuń wspólne ustawienia folderu…`: folder znika z Agentbox, a każdy projekt zachowuje kopię tego, co dziedziczył, więc w plikach nic się nie zmienia.

`project own` i `project follow` to przełącznik `Ustawienia: Z folderu / Własne` w inspektorze projektu:

- `project own <projekt>` daje projektowi własne ustawienia. Startuje dokładnie od tego, co dziedziczył — wyboru, ustawienia `.gitignore` i wyłączonych globalnych serwerów MCP — więc pliki się nie zmieniają, dopóki ich nie edytujesz przez `project set`, `mcp assign`, `docs assign` albo `plugin assign`.
- `project follow <projekt...>` przełącza projekty z powrotem na ustawienia folderu. Ich własny wybór jest wtedy usuwany, dlatego bez `--yes` polecenie tylko mówi, co się stanie.

Projekt korzystający z ustawień folderu odrzuca `project set` (poza `--name` i `--path`), `mcp assign`, `docs assign` i `plugin assign`. Komunikat podaje obie drogi: `project root-set <folder>` dla całego folderu albo `project own <projekt>`.

## Synchronizacja skilli

```bash
agentbox sync project sklep
agentbox sync project sklep --dry-run
agentbox sync all
agentbox sync global --skills seo-audit,docx --tags seo --tools claude,opencode
agentbox sync global --exclude docx
agentbox sync global --docs zasady-globalne --dry-run
agentbox sync global --no-doc
agentbox sync global --dry-run
agentbox global adopt-changes
agentbox global adopt-changes --yes
```

`sync project` i `sync all` synchronizują razem skille, MCP, dokumenty i pluginy Claude Code wybrane dla projektu, tą samą ścieżką transakcyjną co GUI: przed zapisem powstaje backup projektu, a błąd cofa zmiany. Plugin jest instalowany tylko wtedy, gdy projekt jeszcze go nie deklaruje — ten już zainstalowany nie kosztuje wywołania CLI Claude Code. `sync all` pomija projekty, których folderu nie ma na dysku, i wypisuje je jako `? nazwa — brak folderu, pominięto` (to nie jest błąd). Zatrzymuje serię na pierwszym błędzie i wypisuje wynik dla każdego projektu — `✓` zsynchronizowany, `✗` cofnięty, `–` pominięty. Jeśli którykolwiek projekt został cofnięty albo pominięty, polecenie po wypisaniu raportu kończy się kodem 1.

`sync global` zapisuje wybór skilli, tagów, dokumentu i narzędzi, a następnie kopiuje skille do katalogów użytkownika (`~/.claude/skills`, `~/.codex/skills`, `~/.config/opencode/skills`, `~/.vibe/skills`), a dokument do plików instrukcji użytkownika. Wywołany bez `--skills`, `--tags` i opcji dokumentu używa wyboru zapisanego wcześniej w aplikacji. Wykluczenia ustawione w aplikacji zostają; skill podany wprost w `--skills` przestaje być wykluczony, a `--exclude a,b` zastępuje listę wykluczeń (`--exclude ""` ją czyści). Jeśli zapis do któregoś klienta się nie powiedzie, pozostali klienci — skille i dokumenty — wracają do stanu sprzed polecenia.

`--docs <id>` albo `--doc-tags <tag>` wybiera dokument dla Tego Maca, a `--no-doc` go odpina; skille zostają wtedy takie, jak były zapisane. Dokument trafia do `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, `~/.config/opencode/AGENTS.md` i `~/.vibe/AGENTS.md` zaznaczonych narzędzi, a wiersz `<narzędzie> dokument:` mówi, co się z nim stanie: `+id` (dodany), `~id` (nowa treść), `-id` (usunięty) albo `bez zmian`.

`--dry-run` pokazuje planowane zmiany bez zapisu — również bez zapisu wyboru podanego w `--skills`, `--tags`, `--exclude`, `--docs` i `--tools`. Skill zmieniony wprost w katalogu użytkownika dostaje osobny wiersz `! <narzędzie>: <skill> zmieniony w …`, bo synchronizacja by go nadpisała. Klient, którego kopie już odpowiadają bibliotece, nie jest przepisywany.

`global adopt-changes` to `project adopt-changes` dla Tego Maca: bez `--yes` wypisuje zarządzane skille zmienione w katalogach użytkownika od ostatniej synchronizacji, z `--yes` zastępuje nimi kopie w bibliotece. Skille z Git są oznaczone i pomijane.

Synchronizacja zatrzymuje się, jeśli w katalogu docelowym istnieje katalog skilla o tej samej nazwie, którego Agentbox nie ma w swoim manifeście. Ręcznie napisany skill nie zostanie nadpisany — usuń go lub zmień nazwę, jeśli ma go zastąpić wersja z biblioteki.

## Pełny workflow

```bash
agentbox refresh
```

`refresh` wykonuje kolejno: przygotowanie aktualizacji skilli Git, pełny backup **przed** przyjęciem sprawdzonych wersji oraz transakcyjną synchronizację skilli, MCP, dokumentów i pluginów we wszystkich projektach. Nieudane sprawdzenie repozytorium zatrzymuje ten pełny workflow przed aktualizacją; `refresh` wypisuje wtedy każdy skill, którego nie udało się sprawdzić, z powodem (np. folder przeniesiony przez autora repozytorium) i kończy się kodem 1. Błąd synchronizacji zatrzymuje serię; projekt, który go zgłosił, korzysta z rollbacku, a projekty zakończone wcześniej pozostają zsynchronizowane.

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

agentbox mcp assign sklep --servers context7 --tags seo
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

`mcp assign` zastępuje bezpośrednie serwery i tagi MCP projektu. Nieznana nazwa w `--servers` odrzuca całe polecenie i niczego nie zmienia. Wartości `--env` i `--headers` w `server add` są odwołaniami do zmiennych systemowych (`TOKEN=TOKEN` znaczy „weź zmienną `TOKEN`”). `mcp preview` wypisuje pliki tak, jak zostaną zapisane — łącznie z tokenami zapisanymi jako wartości lokalne — i zaczyna od ostrzeżenia o tym.

`mcp import` to `Dodaj serwer → Wklej JSON…`: czyta JSON w formacie `mcpServers` (albo definicję jednego serwera) z pliku lub ze standardowego wejścia (`-`). Bez `--yes` wypisuje znalezione serwery i to, czy zastąpią istniejące; z `--yes` je zapisuje. `--servers` zawęża import do wybranych nazw; nazwa, której nie ma w pliku, przerywa import. Serwer o istniejącej nazwie jest zastępowany, ale zachowuje swoje tagi i włączenie. Wartość `${VAR}` staje się odwołaniem do zmiennej systemowej, każda inna — wartością lokalną w `mcp.json`.

`mcp export` wypisuje cały `mcpServers` (albo jeden serwer) jako czysty JSON, gotowy do zapisania w pliku i ponownego importu. **Wartości są wypisane wprost, łącznie z tokenami** — nie wklejaj tego w publiczne miejsca. `mcp server edit --file` przyjmuje JSON jednego serwera w tym samym kształcie co `mcp export <serwer>` i w całości zastępuje jego `command`/`args`/`url`/`env`/`headers`; tagi i włączenie zostają. To odpowiednik widoku JSON w edytorze serwera.

`server disable`/`server enable` to przełącznik `Włączony` w edytorze serwera: wyłączony serwer zostaje w bibliotece, ale synchronizacja go nie zapisuje (uruchom potem `agentbox sync all`). `server tag` zastępuje tagi serwera, `server duplicate` tworzy niezależną kopię pod nową nazwą, a `mcp usage` mówi, gdzie serwer faktycznie trafia — jak `agentbox usage` dla skilli.

`mcp server remove` usuwa serwer z biblioteki i jego bezpośrednie przypisania do projektów — tak samo jak `Usuń` przy serwerze w aplikacji.

### Globalne serwery Codex i Claude Code

Codex CLI, jego wtyczka IDE i aplikacja ChatGPT Desktop dzielą jeden plik `~/.codex/config.toml` — serwer MCP dodany w dowolnym z nich ładuje się automatycznie w każdym projekcie. Claude Code ma podobny mechanizm: serwer dodany w zasięgu `user` (`~/.claude.json`) też trafia do każdego projektu. Agentbox nie zarządza tymi plikami — tylko je odczytuje i pozwala wyłączyć wybrany serwer dla jednego projektu, bez ruszania globalnej definicji.

```bash
agentbox mcp global list sklep
agentbox mcp global disable sklep codex apple-mail
agentbox mcp global enable sklep codex apple-mail
agentbox sync project sklep

# folder ze wspólnymi ustawieniami — jedna decyzja dla wszystkich jego projektów
agentbox mcp global list praca --folder
agentbox mcp global disable praca codex apple-mail --folder
agentbox sync all
```

```bash
agentbox mcp global defaults
agentbox mcp global defaults add codex apple_mail
agentbox mcp global defaults remove codex apple_mail
```

`defaults` decyduje, z czym startuje **następny** dodany projekt albo folder. Wyłączanie globalnego serwera jest z natury per projekt, więc bez tego projekt dodany za miesiąc znów widziałby go jako aktywny. Istniejące projekty nie są tym ruszane — zmiana obowiązuje wyłącznie przy tworzeniu nowej pozycji, więc można ją włączać i wyłączać bez skutków ubocznych.

`--folder` adresuje folder nadrzędny zamiast pojedynczego projektu. To jedyny sposób, żeby zmienić wybór dla projektu, który dziedziczy ustawienia z folderu — jego własny wpis nie zawiera niczego, co dałoby się zmienić. Próba użycia takiego projektu wprost kończy się błędem, który podaje nazwę folderu i gotową komendę.

`global disable`/`global enable` tylko zapisują wybór — trzeba potem zsynchronizować projekt, żeby trafił do plików. Dla Codexa Agentbox dopisuje do `.codex/config.toml` samo `enabled = false` (bez powtarzania `command`/`args` — to udokumentowany sposób Codexa na nadpisanie jednego pola z warstwy globalnej). Dla Claude Code nazwa trafia do `disabledMcpServers` w `.claude/settings.local.json`, obok pozostałych, niezwiązanych z Agentboksem ustawień w tym pliku, które zostają nietknięte. Ten plik jest dopisywany do `.git/info/exclude` dopiero wtedy, gdy faktycznie trafi do niego wyłączenie — i pod własnym nagłówkiem, nie razem z plikami MCP, które mogą zawierać sekrety.

## Dokumenty

```bash
agentbox docs list
agentbox docs new standard --tags backend --file agents.md
agentbox docs edit standard [--name "Standard"] [--file agents.md|-]
agentbox docs tag standard backend web
agentbox docs usage standard
agentbox docs assign sklep --docs standard --tags backend
agentbox docs preview sklep
agentbox docs sync sklep
agentbox docs delete standard
```

`docs edit` zmienia nazwę wyświetlaną (`--name`) i/lub treść (`--file`) dokumentu — jak edytor dokumentu w aplikacji; projekty z tym dokumentem od razu pokazują go jako nieaktualny. `docs usage` mówi, gdzie dokument faktycznie trafia.

`docs assign` zastępuje bezpośrednie dokumenty i tagi projektu — dokładnie jak `mcp assign`, łącznie z odrzuceniem nieznanego identyfikatora w `--docs`. `AGENTS.md` zmieniony w projekcie od ostatniej synchronizacji zatrzymuje `docs sync` i `sync project`: przenieś zmianę do dokumentu w bibliotece albo usuń plik. Do jednego projektu może pasować tylko jeden dokument naraz; więcej dopasowań przez tagi jest konfliktem, który `docs preview`/`docs sync` zgłoszą zamiast wybrać dowolny.

Zsynchronizowany dokument ląduje jako `AGENTS.md` (pełna treść) i `CLAUDE.md` (wygenerowany import `@AGENTS.md`) w katalogu głównym projektu, niezależnie od tego, jakie narzędzia ma projekt zaznaczone.

## Pluginy Claude Code

```bash
agentbox plugin list
agentbox plugin add "Claude SEO" claude-seo@agricidaniel-claude-seo --marketplace AgriciDaniel/claude-seo
agentbox plugin add "Tylko tu" narzedzie@vendor --scope local
agentbox plugin set "Claude SEO" [--name x] [--plugin p@m] [--marketplace źródło] [--scope project|local]
agentbox plugin assign sklep --plugins "Claude SEO,Miodkuj"
agentbox plugin remove "Claude SEO"

agentbox plugin installed sklep
agentbox plugin install sklep narzedzie@vendor [--marketplace vendor/repo] [--scope project|local]
agentbox plugin uninstall sklep narzedzie@vendor
```

`plugin list` wypisuje definicje z biblioteki: nazwę, identyfikator `plugin@marketplace`, źródło marketplace, zakres i to, gdzie definicja jest wybrana — z tym samym liczeniem co `agentbox usage`, więc widać dziedziczenie z folderu nadrzędnego.

`plugin add` zapisuje definicję w bibliotece. Pierwszy argument to nazwa własna, którą potem podajesz w `assign`, drugi to identyfikator, którego użyje Claude Code. `--marketplace` wskazuje źródło (repozytorium GitHub albo URL) i jest opcjonalne dla pluginu z już dodanego marketplace'u. `--scope project` (domyślnie) zapisuje wybór w `.claude/settings.json`, czyli wspólnie z zespołem; `--scope local` — w `.claude/settings.local.json`, czyli tylko na tym Macu.

`plugin assign` zastępuje wybór pluginów projektu, dokładnie jak `mcp assign` i `docs assign`; pusta lista czyści wybór. Projekt, który dziedziczy ustawienia z folderu nadrzędnego, jest odrzucany z wyjaśnieniem — wybór należy wtedy do folderu. Samo przypisanie niczego nie instaluje: robi to dopiero `agentbox sync project <nazwa>` albo `refresh`, i tylko dla pluginu, którego projekt jeszcze nie deklaruje.

`plugin set` zmienia istniejącą definicję (to, czego nie podasz, zostaje). `plugin remove` usuwa definicję z biblioteki i z wyboru wszystkich projektów, podając przy tym, kogo dotyczyła. Pluginy zainstalowane wcześniej przez Claude Code zostają w projektach — Agentbox przestaje jedynie o nie prosić.

`plugin installed`, `install` i `uninstall` działają na tym, co Claude Code ma faktycznie w projekcie — tak jak sekcja pluginów w `Przegląd` inspektora i `Zainstaluj plugin Claude ręcznie…`. `installed` wypisuje identyfikator, zakres i to, czy plugin jest włączony. `install` instaluje pojedynczy plugin bez definicji w bibliotece, uruchamiając CLI Claude Code. `uninstall` przyjmuje identyfikator z `installed`; jeśli plugin był też wybrany z biblioteki, wybór jest usuwany, żeby synchronizacja go nie przywróciła.

## Kopie zapasowe

```bash
agentbox backup list
agentbox backup create
agentbox backup restore <nazwa> [--yes]
agentbox backup delete <nazwa>
agentbox snapshot list
agentbox snapshot restore <nazwa> [--yes]
```

`backup` to `Ustawienia → Backup i odzyskiwanie → Pełny backup`. Pełny backup zawiera skille, projekty, konfigurację MCP oraz wszystkie zapisane wartości; `agentbox refresh` i aktualizacja skilli tworzą go same. `backup list` wypisuje nazwę, datę i wersję, która go utworzyła, a kopię, której nie da się odczytać, oznacza `✗` z powodem. `backup restore` zastępuje całą bibliotekę zawartością kopii, dlatego bez `--yes` tylko o tym informuje.

`snapshot` to snapshoty biblioteki — automatyczne kopie plików z metadanymi (`catalog.json`, `projects.local.json`, `selections.json`, `mcp.json`, `docs.json`) robione przed każdą ich zmianą. `snapshot restore` przywraca te pliki z wybranego snapshotu (najpierw zapisując snapshot bieżącego stanu); katalog `skills/` się nie zmienia. Bez `--yes` tylko informuje.

Kopie nie są szyfrowane i nie opuszczają tego Maca — chroń folder biblioteki jak plik z hasłami.

## Czego CLI nie ma

Kilka rzeczy jest wyłącznie w aplikacji:

- **podgląd różnicy pliku przy synchronizacji** — `--dry-run` wypisuje, ile wpisów się zmieni; porównanie linia po linii pokazuje okno podglądu synchronizacji;
- **zapis wyboru Tego Maca bez synchronizacji** — `sync global` z opcjami zapisuje wybór i od razu synchronizuje (albo z `--dry-run` niczego nie zapisuje);
- **ustawienia aktualizacji aplikacji i instalacja CLI** oraz **obserwacja folderu biblioteki** — dotyczą okna aplikacji, nie procesu jednorazowego.

## Kody zakończenia i błędy

Powodzenie kończy proces kodem `0`. Błąd jest wypisywany na standardowe wyjście błędów i kończy proces kodem `1`, dzięki czemu CLI może być używane w skryptach. Błąd użycia — nieznana komenda, brak podkomendy albo brak wymaganych argumentów — wypisuje składnię na standardowe wyjście błędów i kończy proces kodem `2`. `agentbox`, `agentbox help` i `--help` to zwykła pomoc z kodem `0`.

`--file -` czyta treść ze standardowego wejścia; dane, które nie są tekstem UTF-8, są odrzucane zamiast tworzyć pusty skill lub dokument. Nieczytelny plik `~/.config/agentbox/root` jest błędem — CLI nie przełącza się wtedy po cichu na domyślną bibliotekę.
