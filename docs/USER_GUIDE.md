# Agentbox — instrukcja użytkownika

## Instalacja CLI

Wersja DMG zawiera aplikację oraz polecenie terminalowe. Po przeniesieniu Agentbox do folderu `Aplikacje` otwórz `Ustawienia → Wiersz poleceń (CLI)` i wybierz `Zainstaluj CLI`. Agentbox utworzy dowiązanie `/usr/local/bin/agentbox`; macOS może poprosić o hasło administratora. Symlink wskazuje plik wewnątrz aplikacji, dlatego aktualizacja Agentbox aktualizuje również CLI.

Po instalacji otwórz nowe okno Terminala i wykonaj np. `agentbox project list`. Polecenie `agentbox update --all` sprawdza i pobiera wszystkie dostępne aktualizacje skilli Git do biblioteki. Nie kopiuje ich automatycznie do projektów — użyj potem `agentbox sync project <nazwa>` albo `Synchronizuj wszystko` w GUI. Komenda `agentbox refresh` sprawdza aktualizacje, tworzy pełny backup przed ich przyjęciem i synchronizuje projekty transakcyjnie. Pełna lista poleceń znajduje się w [instrukcji CLI](CLI.md).

## Nawigacja

Pasek boczny ma trzy pozycje, odpowiadające dwóm pojęciom: rzeczom, które zbierasz, i miejscom, w które trafiają.

| Sekcja | Co w niej jest |
| --- | --- |
| `Biblioteka` | skille, serwery MCP i dokumenty — jedna lista z przełącznikiem typu, wspólnym wyszukiwaniem i filtrem tagów |
| `Projekty` | ten Mac, foldery nadrzędne i projekty w jednej tabeli; zaznaczony wiersz otwiera się w inspektorze po prawej |
| `Ustawienia` | folder biblioteki, aktualizacje, CLI, domyślne dla nowych projektów oraz `Backup i odzyskiwanie` |

Liczba przy `Projekty` w pasku bocznym mówi, ile projektów czeka na synchronizację albo ma problem (pomarańczowa, gdy jest problem: brak folderu albo zablokowana synchronizacja). Szara liczba obok to nowe podfoldery w obserwowanych folderach.

Wcześniej tych pozycji było osiem. `Skille`, `MCP` i `Dokumenty` to jedna biblioteka z trzema rodzajami wpisu, a domyślne ustawienia to konfiguracja projektów, nie osobny ekran. Backup i odzyskiwanie są częścią ustawień. Żadna funkcja nie zniknęła — zmieniła się tylko oś podziału.

## Folder biblioteki

Domyślna lokalizacja to `~/Library/Application Support/Skillbox` — stara nazwa została zachowana, aby aktualizacja nie odcięła wcześniej utworzonych danych. Wybrany folder jest zapisany w jednym miejscu, `~/.config/agentbox/root`, z którego korzystają i okno, i CLI. Wcześniejsze wersje okna trzymały wybór także we własnych ustawieniach; przy pierwszym uruchomieniu 0.45.0 przenosi się on do tego pliku, a gdy oba zapisy wskazywały różne foldery, wygrywa plik, a historia operacji mówi, którego folderu okno przestało używać.

`Ustawienia → Folder biblioteki` (albo `agentbox library move <folder>`) podłącza istniejącą bibliotekę bez kopiowania albo kopiuje bieżącą do pustego katalogu. Gdy bieżąca biblioteka jest niedostępna, nie ma czego kopiować — wskaż wtedy folder istniejącej biblioteki. Nieudane kopiowanie usuwa to, co zdążyło trafić do wybranego folderu, a wybór zapisuje się dopiero po udanym kopiowaniu. Otwarte okno przełącza się na folder wybrany w terminalu po ponownym uruchomieniu. `agentbox library` mówi, którego folderu używa i skąd go wziął.

Zmienna `SKILLBOX_HOME` otwiera inną bibliotekę jednorazowo — w CLI i w oknie (`open -n -a Agentbox --env SKILLBOX_HOME=<folder>`; samo poprzedzenie `open` zmienną nie działa, bo `open` jej nie przekazuje). Okno otwarte w ten sposób nie zapisuje historii operacji, więc próbny przebieg nie miesza się z prawdziwą historią, i nie pozwala zmienić folderu biblioteki — wybór zapisałby się dla kolejnych uruchomień, a to okno i tak zostałoby przy zmiennej. `SKILLBOX_HOME` izoluje bibliotekę, ale nie katalogi użytkownika: `Ten Mac` zapisuje do prawdziwych `~/.claude/skills`, `~/.codex/skills` itd., a synchronizacja z biblioteki testowej usunęłaby z nich skille Twojej biblioteki. Dlatego przy ustawionej zmiennej synchronizacja Tego Maca — w oknie i `agentbox sync global` — odmawia przed jakimkolwiek zapisem (także wyboru); podgląd i `--dry-run` działają.

```text
Skillbox/
├── catalog.json           # katalog skilli, źródła i tagi
├── selections.json        # co jest przypięte do którego miejsca
├── projects.local.json    # projekty i lokalne ścieżki
├── mcp.json               # definicje serwerów MCP, z wartościami
├── docs.json              # definicje dokumentów
└── skills/
    └── nazwa-skilla/SKILL.md
```

`selections.json` odpowiada na jedno pytanie: co trafia w które miejsce. Jeden klucz na miejsce — id projektu, id folderu nadrzędnego albo `global` — a pod nim narzędzia, skille, tagi skilli, wykluczenia, serwery MCP, tagi MCP, dokument, tagi dokumentów i pluginy. Pozostałe pliki trzymają wyłącznie definicje. Wszystkie wartości MCP — także hasła i tokeny — są w `mcp.json` jawnie; chroń folder biblioteki jak plik z hasłami.

## Pierwsze uruchomienie

Pusta biblioteka i pusta lista projektów same podpowiadają pierwszy krok: przyciski dodania skilla z dysku lub z Git, wklejenia konfiguracji MCP i wskazania folderu z repozytoriami.

1. Dodaj skill z lokalnego katalogu albo repozytorium Git.
2. Opcjonalnie ustaw `Ustawienia → Domyślne dla nowych projektów → Edytuj…`, wybierając skille, MCP i dokumenty.
3. Dodaj projekt; formularz startuje z tym wyborem, który możesz zmienić przed zapisem.
4. Przypisz skille bezpośrednio lub przez tagi dynamiczne.
5. Opcjonalnie zaimportuj serwery MCP i przypisz im tagi.
6. W projekcie wybierz `Synchronizuj wszystko`, sprawdź plan zmian i zatwierdź.
7. W `Ustawienia → Backup i odzyskiwanie` włącz automatyczne pełne kopie lokalne lub utwórz kopię ręcznie.

### Dodawanie skilli i grupy

`Dodaj skill → Z folderu na dysku` kopiuje do biblioteki katalog z `SKILL.md`. `Z repozytorium Git` przyjmuje adres i opcjonalny podfolder; każdy znaleziony katalog z `SKILL.md` jest importowany osobno, a kilka adresów można wkleić naraz, po jednym w linii. Link GitHub do konkretnego folderu, np. `https://github.com/anthropics/skills/tree/main/skills/docx`, sam wskazuje repozytorium (`anthropics/skills`), branch (`main`) i podfolder (`skills/docx`).

Listę skilli grupuje `Grupuj i sortuj`: po repozytorium, tagu, źródle albo bez grupowania. Grupa repozytorium nazywa się jak na GitHubie — `właściciel/repo`, np. `anthropics/skills` albo `ChromeDevTools/chrome-devtools-mcp`, z wyszarzonym właścicielem — więc repozytoria o tej samej nazwie (np. kilka `skills`) są osobnymi grupami. Strzałka przy nagłówku zwija grupę; Agentbox pamięta zwinięte grupy.

### Wyszukiwanie i tagi

Pole wyszukiwania w `Biblioteka` przeszukuje nazwy, tagi oraz treść — `SKILL.md` skilli i tekst dokumentów. Wiersz znaleziony tylko po treści ma oznaczenie `w treści`. Serwery MCP są wyszukiwane po nazwie i tagach. Biblioteka pamięta ostatnio otwarty rodzaj wpisu (Skille, MCP, Dokumenty, Pluginy).

`Tagi…` obok filtra tagów pokazuje każdy tag z liczbą skilli, serwerów, dokumentów i miejsc (projektów, folderów, Tego Maca i domyślnych dla nowych projektów), które go używają. `Zmień nazwę…` zmienia tag wszędzie naraz, w jednym zapisie ze snapshotem biblioteki — także w wyborach projektów, więc projekt przypisujący przez stary tag dalej dostaje te same skille. Nazwa, która już istnieje, łączy oba tagi. W terminalu: `agentbox tags` i `agentbox tags rename <stary> <nowy>`.

## Aktualizacje aplikacji

Od wersji 0.3.0 Agentbox używa Sparkle i raz dziennie sprawdza podpisany kanał aktualizacji. W `Ustawienia → Aktualizacje` można osobno włączyć automatyczne sprawdzanie oraz pobieranie, a przycisk `Sprawdź teraz` uruchamia kontrolę ręcznie. To samo polecenie jest dostępne w menu aplikacji.

Numer zainstalowanej wersji i buildu jest stale widoczny na dole paska bocznego. Każde sprawdzenie aktualizacji używa unikalnego parametru URL, dzięki czemu nieaktualna kopia feedu nie jest pobierana z cache.

Każdy obraz aktualizacji jest weryfikowany kluczem EdDSA osadzonym w aplikacji. Prywatny klucz wydawcy pozostaje w macOS Keychain i nie jest przechowywany w repozytorium. Ponieważ wydanie nie ma jeszcze podpisu Developer ID ani notaryzacji Apple, Gatekeeper może wymagać zatwierdzenia aplikacji przez `Otwórz` z menu kontekstowego. Wersję 0.3.0 należy zainstalować ręcznie; mechanizm automatyczny obsłuży następne wydania.

## Podgląd aktualizacji skilli

W `Biblioteka → Skille` kliknij `Sprawdź aktualizacje`. Agentbox pyta najpierw o głowę każdego repozytorium; te, które się nie ruszyły, nie są w ogóle pobierane. Pozostałe pobiera raz i porównuje zawartość poszczególnych skilli, więc commit dotyczący innego skilla albo README repozytorium nie oznacza aktualizacji niezmienionych skilli. Kopię biblioteczną zmienioną lokalnie, bez nowego commitu w źródle, pokazuje `Aktualizuj` przy konkretnym skillu.

Zaznacz aktualizacje do przyjęcia i rozwiń zmienione pliki. Podgląd obejmuje dodania, usunięcia, tekstowe różnice, pliki binarne, uprawnienia skryptów i względne dowiązania wewnątrz skilla. `.git` oraz `.DS_Store` nie są zasobami skilla — nie są też kopiowane przy imporcie, więc skill leżący w korzeniu repozytorium nie zabiera ze sobą jego `.git` (ani do biblioteki, ani do projektów). Folder wskazany przez dowiązanie symboliczne jest kopiowany do biblioteki w całości, a nie jako dowiązanie. Dowiązania wychodzące poza jego katalog i nieobsługiwane typy plików zatrzymują przygotowanie danego skilla z komunikatem.

Przy każdym skillu widać projekty, które go używają. `Przyjmij wybrane` najpierw tworzy pełny backup, a potem zapisuje dokładnie obejrzane wersje. Nowy commit w repozytorium nie zmienia już otwartego podglądu. Jeśli w międzyczasie zmieniła się kopia biblioteczna albo definicja skilla, zapis zostanie zatrzymany — użyj `Sprawdź ponownie`. Wybrane aktualizacje są zapisywane razem; błąd zapisu przywraca wcześniejsze katalogi. Nieudane cofnięcie jest zgłaszane ze ścieżką zachowanej kopii.

Zwykła aktualizacja nie synchronizuje projektów. `Narzędzia → Odśwież bibliotekę i zsynchronizuj projekty` otwiera ten sam podgląd, a po zatwierdzeniu również synchronizuje projekty. Pominięte aktualizacje zostają na później. W CLI podgląd daje `agentbox update --all --dry-run`; ponowne uruchomienie bez tej flagi sprawdza i przyjmuje bieżące wersje.

## Wartości MCP

Podczas analizy JSON Agentbox pokazuje, jak zapisze każdą zmienną środowiskową i każdy nagłówek. `${NAZWA}` jest odwołaniem do zmiennej systemowej — do plików projektu trafia samo odwołanie. W nagłówku `Authorization` odwołaniem jest postać `Bearer ${NAZWA}`; samo `${NAZWA}` bez `Bearer` zostaje zapisane dosłownie, tak jak je wpisano. Każda inna wartość — także token — jest wartością lokalną: zostaje zapisana w `mcp.json` i trafia wprost do plików projektów, do których serwer jest przypisany. Agentbox nie rozpoznaje sekretów automatycznie.

Obsługiwane transporty to lokalny STDIO oraz zdalne HTTP i SSE. `"type": "sse"` jest zachowywany przy imporcie i zapisywany w `.mcp.json` Claude Code jako `sse`; OpenCode i Codex mają jeden rodzaj serwera zdalnego, więc dla nich SSE wygląda tak samo jak HTTP. Vibe obsługuje tylko streamable HTTP, więc serwer SSE przypisany do projektu z Vibe zatrzymuje synchronizację.

Vibe nie rozwija `${NAZWA}` i przekazuje serwerowi STDIO tylko podstawowe zmienne, takie jak `PATH` i `HOME`. Serwer STDIO z odwołaniem do zmiennej systemowej zatrzymuje więc synchronizację projektu z Vibe — zapisz wartość w serwerze albo odznacz Vibe w tym projekcie. Serwer HTTP może pobrać ze zmiennej jeden nagłówek: `Authorization: Bearer ${NAZWA}` albo dowolny inny nagłówek `${NAZWA}`.

Importer przyjmuje zarówno mapę `mcpServers`, jak i pojedynczą definicję, na przykład obiekt zawierający `command`, `args` i `env`. W tym drugim przypadku wpisz nazwę serwera w polu nad przyciskiem „Analizuj” albo zaakceptuj nazwę zaproponowaną z argumentów; `env` nigdy nie jest wtedy traktowane jako osobny serwer. Jeśli macOS wstawi typograficzne cudzysłowy zamiast znaków JSON-a, Agentbox spróbuje je automatycznie poprawić podczas importu.

### Dodawanie serwera

`Biblioteka → MCP → Dodaj serwer` ma dwie drogi: `Ręcznie…` otwiera formularz serwera, a `Wklej JSON…` importer konfiguracji. Konfigurację z instrukcji serwera albo od asystenta AI wklej jako JSON — przed zapisem i tak przejdzie przez analizę, wybór serwerów i klasyfikację wartości. Wersje do 0.44.0 miały też kreator AI korzystający z OpenAI; został usunięty w 0.45.0. Klucz, który zapisał w pęku kluczy (usługa `Agentbox`, konto `openai-api-key`), nie jest już używany — usuniesz go w Pęku kluczy albo poleceniem `security delete-generic-password -s Agentbox -a openai-api-key`.

Usunięcie serwera kasuje go z biblioteki razem z jego bezpośrednimi przypisaniami; pliki projektów zmieniają się przy kolejnej synchronizacji.

- `Zmienna systemowa` — Agentbox zapisuje nazwę zmiennej, a wartość ma dostarczyć środowisko procesu klienta AI.
- Każda zwykła wartość, w tym hasło lub token, trafia jawnie do lokalnego `mcp.json` oraz pełnego backupu lokalnego.

Agentbox nie zgaduje, co jest sekretem: wartość w postaci `${NAZWA}` staje się odwołaniem do zmiennej systemowej, a każda inna jest wartością lokalną. Jeśli token ma nie trafić jawnie do `mcp.json`, ustaw go jako zmienną systemową — sam `mcp.json` jest plikiem czytelnym wyłącznie dla właściciela konta (0600), tak samo jak jego kopie w snapshotach i backupach, ale pozostaje nieszyfrowany.

Wartość z `mcp.json` może zostać zapisana jawnie w wynikowym pliku MCP projektu, jeśli format klienta tego wymaga. Przed synchronizacją Agentbox pokazuje pełną treść wynikowych konfiguracji. Preferuj zmienne systemowe, jeśli klient je obsługuje.

Po imporcie `Biblioteka → MCP` → dwuklik na serwerze (albo „…” → `Szczegóły…`) → `JSON` daje pełną konfigurację jednego serwera jako tekst do ręcznej edycji. Formularz i JSON to dwa widoki tego samego szkicu: przełączenie przenosi niezapisane zmiany, a JSON z błędem zostaje otwarty z opisem problemu. Import i edycja JSON sprawdzają typy pól (`command`, `args`, `url`, `env`, `headers`) i odrzucają niepoprawną strukturę ze wskazaniem ścieżki, zamiast zapisywać puste wartości. Wartości są widoczne wprost, bo Agentbox jest lokalną aplikacją dla jednej osoby.

`Edytuj wszystko jako JSON` na liście serwerów otwiera osobny, prosty widok dla całej konfiguracji naraz: popraw i `Zapisz`, bez kroku analizy i zaznaczania — to edycja własnej konfiguracji, nie import czegoś nowego. Checkboxy przy serwerach pozwalają zaznaczyć kilka naraz i dodać im tagi jedną operacją, tak jak w Bibliotece.

Menu przy serwerze ma także `Duplikuj…`. Wpisz własną nową nazwę techniczną, a Agentbox od razu utworzy niezależną kopię 1:1 transportu, URL-a, argumentów, zmiennych, nagłówków, wartości lokalnych i tagów. Kopia nie przejmuje żadnych przypisań do projektów.

## Podgląd i synchronizacja

### Co trafia do projektu i dlaczego

Zaznacz projekt w tabeli — inspektor po prawej (przycisk w pasku narzędzi go pokazuje i chowa) ma dwie zakładki: `Przegląd` i `Wybór`. `Przegląd` pokazuje skille, MCP, dokumenty i pluginy wybrane przez Agentbox, źródło przypisania (projekt lub folder nadrzędny), pasujące tagi oraz stan plików. Wykluczone skille i wyłączone serwery są widoczne z powodem pominięcia. Widać również elementy, które poprzedni manifest wskazuje do usunięcia. Konflikt nie ukrywa listy przypisań — powód blokady jest pokazany nad nią.

`Definicja…` otwiera wpis biblioteki. Skille mają rozwijane różnice plików. `Przejmij zmiany z projektu…` jest dostępne przy wykrytych lokalnych zmianach, a `Synchronizuj…` w nagłówku inspektora pokazuje wspólny plan, także różnice MCP i dokumentów, zanim cokolwiek zapisze.

`Wybór` to ten sam formularz co przy dodawaniu projektu: narzędzia oraz zwijane sekcje `Skille`, `Serwery MCP`, `Pluginy Claude` i `Więcej opcji` (dokument i `.gitignore`). Nagłówek każdej sekcji mówi, ile jest wybrane i jakie tagi, więc zwiniętą sekcję widać bez rozwijania; Agentbox pamięta, które są zwinięte. Domyślnie zwinięte jest tylko `Więcej opcji`. Pole `Szukaj skilli i serwerów MCP` zawęża obie listy po nazwie lub tagu (bez polskich znaków i wielkości liter); ukrywa tylko wiersze, więc zaznaczenia zostają, a nagłówki `wybrane N z M` liczą wszystkie. Nic nie zapisuje się do kliknięcia `Zapisz` w przypiętym pasku na dole; `Przywróć` odrzuca zmiany. Projekt, który dziedziczy z folderu, zmienia wybór folderu — inspektor mówi wtedy, ile projektów obejmie zmiana. Przełącznik `Ustawienia: Z folderu / Własne` w nagłówku przełącza projekt między ustawieniami folderu a własnymi; przejście na własne zaczyna od tego, co projekt ma dziś, a powrót do folderu pyta o potwierdzenie, bo usuwa własny wybór. Nazwę i folder projektu zmienia `⋯ → Nazwa i folder…`. W terminalu: `agentbox project own <projekt>`, `agentbox project follow <projekt> --yes` i `agentbox project set <projekt> …` (opcje w [instrukcji CLI](CLI.md#projekty)).

Stan MCP opisuje wspólny plik konfiguracyjny — zmiana tego pliku nie oznacza, że zmienił się każdy serwer z osobna. Widok nie sprawdza działania serwerów ani zawartości sesji klienta AI. Globalny wybór skilli ma własny wiersz `Ten Mac` na górze tabeli. Odpowiednik tekstowy to `agentbox project explain <nazwa>`.

### Stan projektów

Agentbox obserwuje folder biblioteki, więc zmiana zrobiona poza aplikacją — skill poprawiony w edytorze, `agentbox` uruchomiony w terminalu, przywrócony backup — odświeża okno sama z siebie, bez klikania. W bibliotece każdy skill pokazuje, gdzie trafia: `Używany przez: N projektów, folder nadrzędny: …` — licząc także projekty, które biorą go przez tag albo przez folder nadrzędny, i pomijając te, które go wykluczają. To samo pytanie zadaje potwierdzenie usunięcia skilla, serwera MCP, dokumentu i definicji pluginu, żeby skala usunięcia była widoczna, zanim je potwierdzisz. W terminalu odpowiada `agentbox usage <skill>`.

`Projekty → Sprawdź stan` sprawdza wszystkie projekty naraz i pokazuje odznakę przy każdym z nich:

- **Aktualny** — pliki projektu odpowiadają bibliotece,
- **Do synchronizacji +N ~N -N** — tyle skilli i wpisów MCP zostanie dodanych, odświeżonych i usuniętych,
- **Zablokowany** — w projekcie leży katalog skilla albo wpis MCP, którego Agentbox nie zarządza; najedź kursorem, aby zobaczyć powód,
- **Brak folderu** — katalog projektu zniknął z dysku. Wszystkie takie projekty usuniesz z Agentbox naraz przez `Więcej → Usuń projekty bez folderu…`; folder sprawdzany jest ponownie w chwili usuwania. W CLI: `agentbox project remove-missing --yes`.

Skill liczy się jako nieaktualny, gdy jego wersja w bibliotece jest nowsza niż ta zapisana w manifeście projektu, albo gdy jego katalog zniknął z projektu. Do tego samego licznika trafia wszystko, co zmieniło treść bez zmiany nazwy: poprawiona komenda albo zmienna serwera MCP, przepisany dokument, a także skill zmieniony wprost w folderze biblioteki, poza aplikacją. Stan porównuje zawartość plików projektu z tym, co zapisałaby synchronizacja, więc odznaka zapala się także wtedy, gdy żaden identyfikator się nie zmienił. Skille i pliki, które są aktualne, nie pojawiają się w żadnym z liczników.

### Pisanie własnego skilla

`Biblioteka → Skille → Napisz własny` tworzy skill bez zakładania katalogu na dysku i bez repozytorium. Podaj nazwę (identyfikator podpowiada się sam), opcjonalny opis i tagi, a treść wpisz albo wklej w polu poniżej. Agentbox dopisze nagłówek YAML z nazwą i opisem. Jeśli wklejona treść zaczyna się od bloku `---`, jest traktowana jak gotowy `SKILL.md` i zapisywana bez zmian — pola nazwy i opisu są wtedy nieaktywne.

Tak utworzony skill jest lokalny, więc później można go poprawiać w aplikacji jak każdy skill dodany z dysku.

### Skill zapisany prosto do folderu biblioteki

Skill można też utworzyć poza Agentbox, zapisując jego katalog bezpośrednio w `skills/` w folderze biblioteki — tak zwykle robi asystent AI, któremu wskaże się ten folder. Agentbox zauważa taki katalog sam (biblioteka jest obserwowana), ale nie dopisuje go do katalogu bez pytania, bo w chwili wykrycia plik może być jeszcze w trakcie zapisu. Nad listą skilli pojawia się baner `Nowe skille w folderze biblioteki` z przyciskiem `Dodaj do biblioteki`; po kliknięciu skill staje się zwykłym skillem lokalnym, który można edytować i przypisywać.

Folder trafia na baner, gdy zawiera `SKILL.md`. Dodać da się go, gdy:

- nazwa folderu składa się z małych liter, cyfr i pojedynczych myślników — ona staje się identyfikatorem skilla,
- pole `name` w nagłówku `SKILL.md`, jeśli jest, zgadza się z nazwą folderu,
- folder nie jest dowiązaniem symbolicznym (taki skill dodaj przez `Dodaj skill → Z folderu na dysku`, wskazując jego cel).

Folder, który nie spełnia któregoś warunku, zostaje na banerze z opisem problemu; po poprawce znika z niego sam. Z terminala to samo robi `agentbox adopt-library` (lista) i `agentbox adopt-library --yes` (dodanie wszystkich poprawnych). Jeśli któryś folder trzeba było pominąć, polecenie kończy się błędem, żeby skrypt to zauważył.

### Edycja skilli

Skille dodane z dysku i napisane w aplikacji można edytować bezpośrednio w aplikacji: wybierz skill i kliknij `Edytuj SKILL.md`. Zapis aktualizuje kopię w bibliotece i od razu oznacza wszystkie projekty z tym skillem jako nieaktualne, więc widać, gdzie trzeba uruchomić synchronizację.

Skill to cały katalog, nie tylko `SKILL.md`: skrypty, szablony i dokumenty pomocnicze są kopiowane do projektów razem z nim, z zachowaniem uprawnień (w tym bitu wykonywalności). W oknie `Nowy skill` wybierasz je przyciskiem `Dodaj skrypty i pliki…`, a do istniejącego skilla lokalnego dodajesz przyciskiem `Dodaj pliki…`. Wybrany folder trafia do skilla pod swoją nazwą, np. `scripts/`; pojedynczy plik ląduje obok `SKILL.md`. Jeśli skill ma już plik lub folder o tej nazwie, Agentbox pyta przed zastąpieniem. `SKILL.md` nie da się podmienić tą drogą, a dowiązanie prowadzące poza skill zatrzymuje operację. Do skilli z Git plików dodać nie można — zastąpiłaby je aktualizacja.

Sekcja `Pliki dodatkowe` w szczegółach skilla wymienia wszystko, co skill niesie poza `SKILL.md`, z rozmiarem i oznaczeniem plików wykonywalnych — warto do niej zajrzeć przed przypisaniem cudzego skilla, bo to kod, który agent może uruchomić. `Pokaż w Finderze` otwiera katalog skilla w bibliotece; zmiany wprowadzone tam ręcznie (usunięcie lub edycja pliku) Agentbox wykrywa i oznacza projekty jako nieaktualne. Skill dodany z folderu na dysku jest przy `Aktualizuj` porównywany z tym folderem, więc pliki dodane tylko w bibliotece pojawią się w podglądzie jako usunięcia.

Checkbox przy nagłówku grupy zaznacza wszystkie widoczne w niej skille. Po zaznaczeniu możesz dodać im wspólne tagi albo wybrać `Usuń`; Agentbox prosi o potwierdzenie, usuwa je z biblioteki i odłącza od przypisań projektów. Skille znikną z katalogów projektów przy ich następnej synchronizacji.

Skille pochodzące z Git są tylko do odczytu. `Aktualizuj` zastępuje taki skill zawartością repozytorium, więc zmiana zrobiona w aplikacji zniknęłaby przy najbliższej aktualizacji. Aby zmienić taki skill, zmodyfikuj repozytorium źródłowe.

### Pluginy Claude w projekcie

Pluginy, które Claude Code ma zainstalowane w projekcie, są na końcu zakładki `Przegląd`, z przyciskiem `Usuń` (sekcja pojawia się tylko wtedy, gdy coś jest zainstalowane). Ręczną instalację otwiera menu `⋯` w nagłówku inspektora → `Zainstaluj plugin Claude ręcznie…`. Podaj opcjonalny marketplace oraz identyfikator pluginu, np. `claude-seo@agricidaniel-claude-seo`. Zakres `Projekt` zapisuje aktywację w `.claude/settings.json`, więc plik można współdzielić z zespołem. `Tylko ten Mac` używa `.claude/settings.local.json` i nie powinien trafiać do repozytorium. Agentbox zleca instalację samemu Claude Code, aby jego zależności i cache pozostały spójne. Przed instalacją sprawdź źródło: plugin może dodawać hooki, serwery MCP oraz programy wykonywalne.

Jeśli plugin ma być używany w wielu projektach, dodaj go raz w `Biblioteka → Pluginy` albo poleceniem `agentbox plugin add <nazwa> <plugin@marketplace> [--marketplace źródło]`; `agentbox plugin assign <projekt> --plugins <nazwy>` wybiera je dla projektu, a `agentbox plugin list` pokazuje, gdzie każda definicja jest używana. W inspektorze projektu, w zakładce `Wybór`, zaznacz definicję w sekcji `Pluginy Claude` i kliknij `Zapisz`. Następne `Synchronizuj` instaluje zaznaczone pluginy przez Claude Code dla tego projektu. Projekt z zaznaczonym, jeszcze niezainstalowanym pluginem ma na liście plakietkę „do zsynchronizowania”, a podgląd synchronizacji rozróżnia pluginy `Już w projekcie` od tych, które zostaną zainstalowane.

Definicję w bibliotece można poprawić (`Edytuj`) — poprawka obowiązuje wszystkie projekty, które ją mają zaznaczoną — albo usunąć. Usunięcie kasuje definicję i wybór we wszystkich projektach, więc synchronizacja przestaje instalować ten plugin; tego, co Claude Code już zainstalował na dysku, nie rusza.

`Usuń` przy pluginie aktywnym w projekcie odinstalowuje go przez Claude Code i jednocześnie odznacza w wyborze tego projektu, więc kolejna synchronizacja go nie przywróci.

Projekt korzystający z ustawień folderu nadrzędnego dziedziczy także wybór pluginów; zmiana w jego zakładce `Wybór` zmienia wybór folderu, o czym inspektor mówi nad formularzem. Sekcja `Pluginy Claude` jest też w ustawieniach folderu i w formularzu nowego projektu.

Jeśli instalacja pluginu nie powiedzie się w trakcie synchronizacji, Agentbox przywraca `.claude/settings.json` i `.claude/settings.local.json` do stanu sprzed niej, więc projekt nie zostaje z połową wybranych pluginów.

W `Biblioteka → Skille` ikona odświeżania najpierw tylko sprawdza dostępne rewizje. Gdy je znajdzie, obok pojawia się pomarańczowy przycisk `Aktualizuj <liczba>` — pobiera wszystkie wykryte aktualizacje do biblioteki. Nie synchronizuje on automatycznie projektów; po aktualizacji użyj `Synchronizuj` dla wybranego projektu albo `Synchronizuj wszystkie projekty`.

Jeżeli chcesz wykonać cały proces jednym kliknięciem, użyj `Narzędzia → Odśwież bibliotekę i zsynchronizuj projekty`. To odpowiednik `agentbox refresh`: sprawdza i pobiera aktualizacje skilli, tworzy pełny backup lokalny, a następnie transakcyjnie synchronizuje wszystkie projekty. Wynik, także błędy poszczególnych projektów, zostaje w historii operacji.

### Przejmowanie skilli i zmian z projektu

`⋯ → Przejmij z projektu…` pokazuje dwie rzeczy naraz i przenosi je do biblioteki jedną decyzją.

**Zmienione w tym projekcie** to zarządzane skille, które zmieniły się w folderze projektu po ostatniej synchronizacji — czyli poprawki zrobione tam, gdzie pracujesz, z otwartym klientem. Przejęcie zastępuje kopię biblioteczną wersją z projektu i odznacza skill jako nowszy, więc pozostałe projekty dostaną tę poprawkę przy swojej synchronizacji, a projekt, z którego pochodzi, od razu jest zgodny z biblioteką. Agentbox pokazuje tu wyłącznie sytuację jednoznaczną: jeśli kopia w bibliotece też się zmieniła — w aplikacji, w terminalu albo bezpośrednio w edytorze — jest to zwykła nieaktualność projektu, a nie coś do oddania. Jeśli biblioteka albo projekt zmieni się po otwarciu listy, przejęcie odmówi zapisu i poprosi o odświeżenie. Nieudane przejęcie przywraca wszystkie katalogi i metadane biblioteki. Dwa projekty, które zmieniły ten sam skill inaczej, zatrzymują operację z nazwami obu — wybierz jeden z nich. Skill pochodzący z Git jest wypisany, ale nieaktywny: `Aktualizuj` i tak zastąpiłoby kopię biblioteczną zawartością repozytorium, więc zmianę trzeba wprowadzić w źródle. To samo w terminalu daje `agentbox project adopt-changes <nazwa> [--yes]`.

**Nieznane bibliotece** to ręcznie napisane katalogi ze `SKILL.md`, których biblioteka jeszcze nie ma.

Jeśli w projekcie leży ręcznie napisany katalog ze `SKILL.md`, którego nie ma w bibliotece, wybierz `⋯ → Przejmij z projektu…`. Agentbox skopiuje wskazane katalogi do biblioteki jako skille lokalne — nic nie znika z projektu. To jest sposób na odblokowanie projektu ze statusem `Zablokowany` bez kasowania własnej pracy. Przejęty skill można od razu przypisać do projektów — także tego, z którego pochodzi: jego katalog jest identyczny z kopią biblioteczną, więc pierwsza synchronizacja przejmuje go pod zarząd Agentbox zamiast zgłaszać konflikt.

### Skille, których Agentbox nie zarządza

Agentbox usuwa i zastępuje wyłącznie katalogi wymienione w swoim manifeście `.skillbox.json`. Jeśli w katalogu docelowym leży katalog skilla o tej samej nazwie, którego w manifeście nie ma — na przykład skill napisany ręcznie w projekcie — synchronizacja zatrzymuje się z komunikatem `Konflikt skilla` i nie zapisuje niczego. Usuń ten katalog albo zmień nazwę skilla w bibliotece, jeśli ma go zastąpić. Ta sama zasada chroni ręcznie dodane serwery MCP oraz ręcznie napisany `AGENTS.md` — z jednym wyjątkiem: plik identyczny bajt w bajt z treścią przypisanego dokumentu jest przejmowany bez pytania, zamiast blokować synchronizację. Ręcznie napisany `CLAUDE.md` nie blokuje — zobacz [Wybór dokumentu w projekcie](#wybór-dokumentu-w-projekcie).

### Wynik synchronizacji wszystkich projektów

`Synchronizuj wszystkie projekty` najpierw liczy plan dla wszystkich projektów i dopiero potem zapisuje. Każdy projekt jest zapisywany transakcyjnie, z własnym backupem. Projekty bez folderu są pomijane i wymienione nad planem — wcześniej jeden taki projekt zatrzymywał synchronizację wszystkich pozostałych. Pierwszy błąd zatrzymuje serię, a okno pokazuje wynik dla każdego projektu osobno: zsynchronizowany, cofnięty do stanu sprzed zmiany albo pominięty. Dzięki temu po błędzie zawsze wiadomo, które projekty zostały zmienione.

Przy dłuższej serii nie trzeba zgadywać, ile jeszcze zostało: w trakcie operacji okno pokazuje pasek postępu z licznikiem `3/30` i nazwą projektu, na którym Agentbox właśnie pracuje. Licznik przechodzi dwie fazy — `Sprawdzam <projekt>`, czyli liczenie planu, a potem `Synchronizuję <projekt>`, czyli zapis — więc widać też, na którym etapie serii jest operacja. To samo dotyczy `Odśwież bibliotekę i zsynchronizuj projekty`. `Sprawdź stan` pokazuje swój licznik obok listy projektów, bez przesłaniania okna. Gdy serię uruchamiasz z okna `Synchronizacja wszystkich projektów`, pasek widać w tym oknie — nie trzeba go zamykać, żeby zobaczyć postęp.

### Gdzie trafiają pliki

| Narzędzie | Skille w projekcie | MCP w projekcie |
|---|---|---|
| Claude Code | `.claude/skills/` | `.mcp.json` |
| Codex | `.codex/skills/` | `.codex/config.toml` |
| OpenCode | `.opencode/skills/` | istniejący `opencode.jsonc` lub nowy `opencode.json` |
| Mistral Vibe | `.vibe/skills/` | `.vibe/config.toml` |

Dokument ląduje niezależnie od listy narzędzi jako `AGENTS.md` i `CLAUDE.md` w katalogu głównym projektu. Jeśli źródłem jest `opencode.jsonc`, podgląd ostrzega, że komentarze i formatowanie zostaną utracone przy przepisaniu pliku.

### OAuth

Serwer logujący się przez OAuth zapisuje się w Agentbox tylko jako URL. Logowanie przez przeglądarkę wykonuje Claude Code, Codex albo OpenCode; token zostaje w magazynie klienta, nie w Agentbox, i synchronizacja go nie nadpisuje. Każde narzędzie uwierzytelnia się osobno. Vibe potrzebuje osobnego bloku OAuth, którego Agentbox nie zapisuje — taki serwer dodaj w Vibe poleceniem `vibe mcp add <url>`.

### Wybór MCP w projekcie

Serwery MCP wybiera się tak samo jak skille: pojedynczo albo dynamicznie według tagów. Oba sposoby można łączyć, a projekt może korzystać równocześnie z dowolnej liczby serwerów, również takich, które wcześniej były traktowane jako wzajemnie wykluczające się warianty.

Tagi dodaje się w szczegółach serwera MCP. Menu `Używane tagi` pokazuje istniejące wartości, co pomaga zachować jednolite nazwy. To samo menu jest dostępne podczas tagowania pojedynczych i wielu skilli. Wielkość liter nie ma znaczenia — tagi są zapisywane małymi literami, a `SEO` i `seo` to ten sam tag. Biblioteka ze starymi przypisaniami presetów (usuniętych jako funkcja w 0.3.1) migruje je automatycznie do bezpośredniego wyboru serwerów przy pierwszym otwarciu — bez utraty przypisań i bez żadnej akcji ze strony użytkownika.

### Serwery klientów

Codex CLI, jego wtyczka IDE i aplikacja ChatGPT Desktop dzielą jeden plik `~/.codex/config.toml` — serwer dodany w którymkolwiek z nich ładuje się automatycznie w każdym projekcie Codexa. Claude Code ma analogiczny mechanizm: serwer dodany w zasięgu `user` (`~/.claude.json`) też trafia wszędzie. `Serwery klientów…` (w inspektorze wiersza `Ten Mac` albo w jego menu `⋯`) pokazuje te serwery od strony narzędzia — po jednym wierszu na serwer, rozwijalnym do listy folderów i projektów, które go widzą. To widok diagnostyczny („gdzie ten serwer jest aktywny”), a nie biblioteka ani miejsce, dlatego otwiera się jako arkusz, a nie jako osobna pozycja w pasku bocznym.

Agentbox nie zarządza tymi plikami i niczego w nich nie nadpisuje — tylko je czyta. Odznaczenie folderu albo projektu przy serwerze zapisuje w bibliotece lokalny override: dla Codexa to samo `enabled = false` w `.codex/config.toml`, bez powtarzania `command`/`args`; dla Claude Code — nazwa w `disabledMcpServers` w `.claude/settings.local.json`, obok pozostałych ustawień w tym pliku. Sam przełącznik zapisuje tylko wybór; na dysk zmiana trafia po `Synchronizuj wszystkie` w `Projekty`, z tym samym podglądem i transakcją co reszta synchronizacji.

Po rozwinięciu serwera folder ze wspólnymi ustawieniami (ikona ⚙️ na liście `Projekty`) pokazuje **każdy** należący do niego projekt osobno, z własnym checkboxem — nie jeden zbiorczy wiersz. Projekt, który dziś dziedziczy ustawienia folderu, ma plakietkę `dziedziczy z folderu`, a jego checkbox pokazuje aktualny, wspólny stan. Odznaczenie takiego projektu pyta o potwierdzenie: to nie jest osobny przełącznik tylko dla tego serwera, tylko ten sam mechanizm co przełącznik `Własne` w inspektorze projektu — projekt zaczyna od dokładnie tego, co ma dziś (skille, serwery MCP, dokument, i to co folder akurat wyłączał globalnie), ale przestaje automatycznie dostawać przyszłe zmiany folderu. Projekty, które tylko leżą w jednym katalogu bez wspólnych ustawień, są pogrupowane pod nazwą tego katalogu wyłącznie wizualnie — każdy zawsze miał własny, niezależny przełącznik.

Po rozwinięciu serwera pierwsza pozycja to `Wyłączaj w nowych projektach i folderach`. Wyłączanie globalnego serwera jest z natury per projekt, więc bez tej opcji projekt dodany za miesiąc znów widziałby go jako aktywny i trzeba by pamiętać o ponownym kliknięciu `Wyłącz wszędzie`. Zaznaczenie nie zmienia niczego w projektach, które już istnieją — decyduje wyłącznie o tym, z czym startuje następny.

Przy nazwie każdego serwera są też dwa linki — `Wyłącz wszędzie` i `Włącz wszędzie` — które stosują ten sam wybór do wszystkich folderów i samodzielnych projektów naraz, bez klikania każdego checkboxa osobno. Działają na poziomie folderów (nie forsują `Własnych ustawień` na każdym projekcie z osobna) — dokładnie odwrotność pojedynczego odznaczenia opisanego wyżej.

### Wybór dokumentu w projekcie

Dokument wybiera się jednym z dwóch sposobów: wprost z listy albo dynamicznie przez tag — nigdy oboma naraz w sposób, który dawałby więcej niż jedno dopasowanie. `AGENTS.md` ma tylko jedną treść, więc jeśli tagi wciągnęłyby dwa różne dokumenty do tego samego projektu, synchronizacja zatrzymuje się z komunikatem `Konflikt dokumentu` zamiast wybierać dowolny z nich — formularz wyboru ostrzega o tym już przy zaznaczaniu tagów.

Zsynchronizowany dokument ląduje jako `AGENTS.md` (pełna treść) i `CLAUDE.md` (jednolinijkowy, wygenerowany import `@AGENTS.md`) w katalogu głównym projektu, niezależnie od tego, jakie narzędzia (Claude/Codex/OpenCode) ma projekt zaznaczone. `CLAUDE.md` nie edytuje się osobno — Claude Code przez import wczytuje treść `AGENTS.md`, więc jeden tekst wystarcza obu. Claude Code od v2.1.277 potrafi czytać `AGENTS.md` sam, ale tylko wtedy, gdy w projekcie ani wyżej nie ma żadnego `CLAUDE.md` ani `CLAUDE.local.md`; import działa zawsze i nie powoduje podwójnego wczytania. Własny `CLAUDE.md` projektu nie blokuje synchronizacji: Agentbox dopisuje na jego końcu oznaczony blok z importem `@AGENTS.md` (znacznik jest komentarzem HTML, który Claude Code pomija przy wczytywaniu), a resztę pliku zostawia bajt w bajt. Plik, który już importuje `AGENTS.md`, zostaje bez zmian. Wyjątkiem jest `CLAUDE.md` powtarzający tylko treść przypisanego dokumentu (z dopisanym blokiem albo bez niego, bez względu na puste linie) — tak zostaje po przeniesieniu własnego `CLAUDE.md` do biblioteki. Agentbox zastępuje go wtedy samym `@AGENTS.md`, żeby Claude Code nie wczytywał tej samej treści dwa razy; tekst zostaje w dokumencie w bibliotece, a odpięcie dokumentu usuwa taki plik razem z `AGENTS.md`. Odpięcie dokumentu albo sprzątanie projektu usuwa tylko ten blok — a wygenerowany w całości `CLAUDE.md` znika razem z `AGENTS.md`. Jeśli `AGENTS.md` został zmieniony w projekcie od ostatniej synchronizacji (np. agent coś do niego dopisał), Agentbox go nie nadpisze ani nie usunie: projekt pokazuje się jako zablokowany, dopóki nie przeniesiesz zmiany do dokumentu w bibliotece albo nie usuniesz pliku.

### Wykluczenia w projekcie

Projekt może wciągać skille tagiem i jednocześnie pomijać wybrane pozycje. Zaznaczenie tagu skilli od razu zaznacza na liście `Skille` wszystkie skille z tym tagiem, a przy nazwie każdego widać tag, przez który wchodzi (np. `#web`). Odznaczenie takiego skilla pomija go w tym jednym miejscu — to jest wykluczenie, osobnej sekcji `Wykluczenia` już nie ma. Ponowne zaznaczenie cofa wykluczenie. Skill bez pasującego tagu zaznacza się i odznacza zwyczajnie. Serwery MCP wciągnięte tagiem są zaznaczone i zablokowane — serwerów nie da się wykluczać, więc pomija się je, odznaczając tag.

### Usuwanie projektu i sprzątanie plików

Usunięcie projektu daje dwie możliwości. `Usuń tylko z Agentbox` zostawia folder projektu nietknięty. `Usuń i posprzątaj pliki w projekcie` dodatkowo kasuje katalogi skilli, wpisy MCP i dokument `AGENTS.md`/`CLAUDE.md` wymienione w manifestach Agentbox — wyłącznie je. Plik konfiguracyjny, który w całości pochodził z Agentbox, znika razem z wpisami; ręcznie dodane skille, serwery MCP i pliki dokumentów zostają. Przed sprzątaniem powstaje tymczasowa kopia do cofnięcia operacji w razie błędu. Po sukcesie jest usuwana; nie trafia na listę odzyskiwania. Aby odtworzyć pliki z biblioteki, dodaj projekt ponownie, wybierz jego konfigurację i zsynchronizuj. Ręcznych zmian w usuniętych kopiach projektu nie odtwarza ponowna synchronizacja.

Zmiana folderu projektu w `⋯ → Nazwa i folder…` najpierw sprząta w ten sam sposób pliki Agentbox w starym folderze, a dopiero potem zapisuje nową ścieżkę. Jeśli stary folder już nie istnieje (został przeniesiony), nie ma czego sprzątać — pliki przeniosły się razem z nim.

Pliki i manifesty powstają tylko wtedy, gdy projekt ma co synchronizować — projekt bez wybranych skilli, serwerów MCP i dokumentu pozostaje nietknięty, a odznaczenie narzędzia sprząta jego pliki skilli/MCP przy kolejnej synchronizacji.

### Ochrona przez .gitignore projektu

W zakładce `Wybór`, w sekcji `Więcej opcji`, można włączyć `Dopisuj wygenerowane pliki MCP do .gitignore projektu`. `.git/info/exclude`, którego Agentbox używa domyślnie, chroni tylko ten jeden klon — kolega z zespołu, który sklonuje repozytorium, nie jest chroniony wcale. `.gitignore` jedzie z repozytorium, więc obejmuje wszystkich. Agentbox dopisuje wyłącznie własny, oznaczony blok i nigdy nie usuwa istniejących wpisów. Opcja jest domyślnie włączona dla nowych projektów i wyłączona dla tych utworzonych wcześniej.

### Skille i dokument globalny

Wiersz `Ten Mac` na górze tabeli `Projekty` synchronizuje wybrane skille i jeden dokument do katalogów użytkownika, a nie do projektu. Są wtedy widoczne we wszystkich sesjach danego klienta. Skille trafiają do:

- Claude Code — `~/.claude/skills`,
- Codex — `~/.codex/skills`,
- OpenCode — `~/.config/opencode/skills`,
- Mistral Vibe — `~/.vibe/skills`.

Dokument wybrany w sekcji `Dokument` trafia w całości do pliku instrukcji użytkownika każdego zaznaczonego klienta:

- Claude Code — `~/.claude/CLAUDE.md` (pełna treść, nie import `@AGENTS.md` jak w projekcie),
- Codex — `~/.codex/AGENTS.md`,
- OpenCode — `~/.config/opencode/AGENTS.md`,
- Mistral Vibe — `~/.vibe/AGENTS.md`.

Plik w projekcie (`AGENTS.md`, `CLAUDE.md`) nadal działa obok niego — klienci wczytują oba, a przy sprzecznych zasadach zwykle wygrywa ten bliższy projektu. Obowiązują te same reguły co w projekcie: pasować może tylko jeden dokument, własny plik o innej treści zatrzymuje synchronizację z komunikatem `Konflikt dokumentu` (pusty plik jest przejmowany), a odznaczenie dokumentu albo narzędzia usuwa wyłącznie plik zapisany przez Agentbox. Obok każdego pliku powstaje manifest `.skillbox/docs-manifest.json` (np. `~/.codex/.skillbox/`). Skille i dokumenty są zapisywane razem: błąd przy którymkolwiek pliku cofa wszystkie wcześniejsze zmiany tej synchronizacji.

Zaznacz wiersz `Ten Mac`, a w inspektorze narzędzia, skille lub tagi oraz dokument. Kolumna `Stan` pokazuje, czy katalogi użytkownika odpowiadają wyborowi. `Podgląd` w inspektorze na bieżąco pokazuje planowane dodania, aktualizacje i usunięcia, `Zapisz` zapamiętuje wybór w `selections.json` pod kluczem `global`, a `Synchronizuj` (albo `Zapisz i synchronizuj`) zapisuje zmiany na dysku. Odznaczenie skilla usuwa go z katalogu użytkownika przy kolejnej synchronizacji — również tutaj usuwane są wyłącznie katalogi z manifestu Agentbox.

Skill poprawiony wprost w katalogu użytkownika, np. w `~/.claude/skills/<skill>`, synchronizacja zastąpiłaby wersją z biblioteki. Dlatego `Podgląd` wymienia go jako zmianę w kopii, a przycisk `Przejmij zmiany do biblioteki…` (po potwierdzeniu) kopiuje tę wersję do biblioteki — tak jak `Przejmij z projektu…` w projekcie. W CLI: `agentbox global adopt-changes` wypisuje takie skille, a z `--yes` je przejmuje; `agentbox sync global --dry-run` dopisuje ostrzeżenie `!` przy każdym z nich. Skilla z Git nie da się przejąć — zmianę trzeba wprowadzić w repozytorium źródłowym. Klient, którego kopie już odpowiadają bibliotece, nie jest przepisywany przy synchronizacji.

### Używane narzędzia

`Ustawienia → Ogólne → Używane narzędzia` wybiera klientów, z których korzystasz na tym Macu; co najmniej jeden musi zostać włączony. Edytory projektów, folderów i skilli globalnych pokazują tylko włączonych klientów. Synchronizacja pomija wyłączonych całkowicie — niczego dla nich nie zapisuje i niczego nie usuwa, także w katalogach użytkownika. Wybór w projektach się nie zmienia: wyłączony klient zostaje zapisany w projekcie i wraca do synchronizacji po ponownym włączeniu.

To co innego niż odznaczenie klienta w ustawieniach projektu: odznaczenie usuwa przy kolejnej synchronizacji pliki, które Agentbox zapisał dla tego klienta. `Usuń i posprzątaj pliki` usuwa pliki wszystkich klientów, także wyłączonych.

### Mistral Vibe

Skille trafiają do `.vibe/skills/`, a serwery MCP do bloku `[[mcp_servers]]` na końcu `.vibe/config.toml`; pozostałe ustawienia w tym pliku zostają bez zmian. Vibe czyta folder `.vibe/` projektu tylko wtedy, gdy folder jest zaufany. Zaufane foldery Vibe trzyma w `~/.vibe/trusted_folders.toml`, a `vibe --trust` ufa folderowi na jedno uruchomienie. Serwery z projektu łączą się z serwerami z `~/.vibe/config.toml` po nazwie: serwer o tej samej nazwie zastępuje globalny, a pozostałe globalne działają dalej. Istniejące projekty nie dostają Vibe same: zaznacz go w ustawieniach projektu albo folderu, albo dodaj wszędzie naraz poleceniem `agentbox project add-tool vibe`. Własny serwer o nazwie przypisanego serwera zatrzymuje synchronizację, tak jak w innych klientach. Serwer logujący się przez OAuth dodaj w samym Vibe (`vibe mcp add <url>`), a nie przypisuj go w Agentbox do projektu z Vibe: wpis z projektu nie ma danych logowania, a zastąpiłby globalny wpis o tej samej nazwie. Vibe nie ma też odpowiednika wyłączania serwerów globalnych w jednym projekcie, więc ta opcja dotyczy tylko Codex i Claude Code.

### Domyślne dla nowych projektów

`Ustawienia → Domyślne dla nowych projektów → Edytuj…` to lokalny szablon dla nowych projektów. Wybierz w nim klientów, skille, serwery MCP i dokumenty. `Dodaj projekt` oraz `Dodaj wiele` mają przełącznik `Zacznij od: Domyślne ustawienia / Pusty wybór`; zestaw można zmienić przed zapisem. Edycja domyślnych nie zmienia istniejących projektów ani folderów nadrzędnych.

### Dodawanie wielu projektów

W sekcji `Projekty` wybierz `Dodaj wiele`, a następnie wskaż folder nadrzędny. Agentbox pokaże jego bezpośrednie, nieukryte podfoldery. Zaznacz projekty i ustaw wspólne narzędzia, pojedyncze skille i MCP, dynamiczne tagi obu typów, wykluczenia oraz opcję `.gitignore`. Podfolder zapisany już jako projekt jest oznaczony i nie można dodać go ponownie.

### Ustawienia folderu nadrzędnego

Domyślnie ustawienia z `Dodaj wiele` zapisują się **na folderze nadrzędnym**, a jego podfoldery je dziedziczą. Zmiana w folderze obejmuje od razu wszystkie projekty, które z niego korzystają — nie trzeba edytować każdego z osobna. Ustawienia folderu otwiera dwuklik na nagłówku grupy, `⋯ → Ustawienia folderu…` albo przycisk w inspektorze zaznaczonej grupy.

Projekty dodane wcześniej — pojedynczo albo przed pojawieniem się folderów nadrzędnych — też mogą dostać wspólne ustawienia. W menu `⋯` nagłówka ich grupy (oraz w inspektorze grupy) jest `Wspólne ustawienia…`. Formularz startuje od sumy tego, czego projekty w folderze już używają — skilli, MCP i pluginów — więc utworzenie folderu niczego nikomu nie zabiera, a przy każdym projekcie widać, co dokładnie się zmieni (`bez zmian`, `+2 skilli`, `−1 MCP`, `inny dokument`, `+1 globalnych MCP`). Jeśli projekty używają różnych dokumentów, formularz niczego nie wybiera za ciebie: trzeba wskazać dokument i potwierdzić zmianę. Folder zachowuje wyłączenia globalnych serwerów wspólne dla wszystkich przechodzących projektów. Odznaczony projekt zostaje w folderze, ale zachowuje własne ustawienia.

Pojedynczy projekt może wyłamać się z tego schematu: w inspektorze przełącznik `Ustawienia` przełącza między `Z folderu „…”` a `Własne`. Projekt zaczyna wtedy od tego, co dostawał z folderu, więc odejście od wspólnych ustawień nic nie zmienia, dopóki czegoś nie poprawisz. Na liście projektów widać obie sytuacje: projekt, który dziedziczy z folderu, ma przy nazwie małą strzałkę z podpowiedzią; projekt, który się wyłamał, ma zamiast niej pomarańczową plakietkę `Własne ustawienia` — od razu widać, że zmiana w folderze nadrzędnym go nie obejmie.

Odznaczenie `Zapisz ustawienia na folderze nadrzędnym` przy dodawaniu wraca do dawnego zachowania: każdy projekt dostaje własną kopię ustawień, bez dziedziczenia.

Usunięcie ustawień folderu (menu „…” w nagłówku grupy → `Usuń wspólne ustawienia folderu…`) nie rusza projektów. Każdy, który dziedziczył, dostaje kopię tego, co dotąd dostawał — łącznie z przypisaniami MCP — więc do repozytoriów trafia dokładnie to samo co przed usunięciem.

### Nowe podfoldery

Folder nadrzędny z włączoną opcją `Pytaj, gdy w tym folderze pojawi się nowy podfolder` jest sprawdzany:

- przy uruchomieniu aplikacji,
- po każdym powrocie do Agentbox z innej aplikacji — repozytoria klonuje się w terminalu, więc nowy podfolder czeka już po przełączeniu okna,
- po każdej zmianie danych w aplikacji,
- na żądanie, przyciskiem `Sprawdź stan` w sekcji `Projekty`.

Wykrywanie jest własnością folderu nadrzędnego, nie listy projektów: dopóki folder nie istnieje, nie ma czego skanować. Projekty pogrupowane po ścieżce dostają go przez `⋯ → Wspólne ustawienia…` w nagłówku grupy.

Podfoldery, które leżą w folderze w chwili jego tworzenia i nie stają się projektami, są uznawane za znane — odznaczenie podfolderu przy dodawaniu jest odpowiedzią, a nie odłożonym pytaniem. Wyłącza to opcja `Pytaj tylko o podfoldery, które pojawią się od teraz`, a `Przywróć pominięte` w ustawieniach folderu przywraca je wszystkie.

Nowy podfolder — na przykład świeżo sklonowane repozytorium — pojawia się jako baner nad listą projektów, a liczba wykrytych folderów jest widoczna jako plakietka przy `Projekty` w menu bocznym. `Przejrzyj…` otwiera listę wykrytych folderów, w której można:

- `Dodaj i synchronizuj…` — dodaje projekty i otwiera podgląd synchronizacji z dokładnymi ścieżkami i zmianami; nic nie trafia do projektów przed jego zatwierdzeniem (ten sam przycisk jest na banerze),
- `Dodaj bez synchronizacji` — dodaje projekty i zostawia synchronizację na później,
- `Pomijaj zaznaczone` — zapamiętuje odmowę, więc Agentbox nie zapyta o te foldery ponownie,
- `Później` — zostawia pytanie na następny raz.

Usunięcie projektu należącego do obserwowanego folderu jest traktowane jak odmowa: jego podfolder nie wraca jako propozycja. Listę pominiętych folderów czyści przycisk `Przywróć pominięte` w ustawieniach folderu.

Lista projektów grupuje projekty według folderu nadrzędnego, a pozostałe — według ich bezpośredniego folderu — i pokazuje pełną ścieżkę grupy. Nagłówek zwija pojedynczą grupę, a `Więcej → Rozwiń/Zwiń wszystko` wszystkie naraz; Agentbox pamięta zwinięte grupy po ponownym uruchomieniu. Nagłówek grupy pokazuje, ile jej projektów czeka na synchronizację i ile ma problem, a `⋯ → Synchronizuj grupę…` otwiera ten sam podgląd co synchronizacja wszystkich. Przycisk `Synchronizuj` pojawia się w wierszu tylko wtedy, gdy projekt ma zmiany do zapisania; aktualne wiersze mają sam status i menu `⋯`. Projekty bez folderu są w nim pomijane.

W grupie najpierw stoją projekty wymagające uwagi (zablokowane, bez folderu, do synchronizacji), potem pozostałe alfabetycznie. Kolumna `Wyjątki` pokazuje tylko to, czym projekt różni się od reszty grupy: własne ustawienia w folderze nadrzędnym, innych klientów albo inne tagi skilli niż większość grupy. Przycisk `Synchronizuj` jest niebieski tylko przy projektach, które mają coś do zapisania.

Pole wyszukiwania w pasku okna filtruje projekty po nazwie i ścieżce, a przełącznik `Wszystkie · Do synchronizacji · Problemy` z liczbami zostawia tylko projekty w danym stanie. Podczas szukania i filtrowania grupy są rozwinięte, a te bez pasujących projektów — ukryte.

Projekty to tabela z kolumnami `Projekt`, `Stan`, `Wyjątki` i `Akcje` — szerokość kolumn można zmieniać. Zaznacza się je jak pliki w Finderze: kliknięciem, z ⌘ lub ⇧, ⌘A albo strzałkami; zaznaczenie grupy oznacza jej widoczne projekty. Dwuklik albo Return otwiera konfigurację projektu (przy grupie — ustawienia folderu), a klawisz Delete pyta o usunięcie zaznaczonych. Gdy zaznaczonych jest kilka projektów, pasek akcji zamienia się na pasek zaznaczenia: `Synchronizuj` (z podglądem, pomija projekty bez folderu), `Ustawienia folderu` (przełącza projekty z własnymi ustawieniami z powrotem na ustawienia ich folderu — ich własny wybór jest usuwany, a pliki zmieniają się przy synchronizacji) i `Usuń` (te same dwie opcje co przy pojedynczym projekcie, jednym zapisem). Prawy przycisk myszy na kilku zaznaczonych wierszach pokazuje te same akcje, a na jednym — menu tego projektu albo grupy, takie samo jak pod „…”. Przycisk `Synchronizuj wszystkie projekty` tworzy wspólny podgląd całej listy przed pierwszym zapisem. Następnie synchronizuje projekty kolejno; każdy z nich zachowuje własny backup, transakcyjny zapis skilli i MCP oraz rollback w razie błędu.

Podgląd projektu pokazuje osobno dla każdego klienta — Claude, Codex, OpenCode i Vibe:

- docelowy katalog skilli;
- skille dodawane, ponownie zapisywane i usuwane;
- serwery MCP dodawane i usuwane;
- `Co się zmieni w pliku` — różnicę między tym, co leży na dysku, a tym, co zostanie zapisane, linia po linii; niezmieniona część długiego pliku jest zwinięta, a plik o już właściwej treści mówi wprost, że nic nie zostanie zapisane;
- `Cała treść po zapisie` — pełną wynikową treść pliku.

Synchronizacja skilli i MCP jest jedną operacją. Przed zapisem Agentbox tworzy tymczasową kopię zarządzanych katalogów i plików. Jeśli którykolwiek etap zakończy się błędem, wcześniejsze zmiany tej operacji są wycofywane. Po sukcesie lub udanym cofnięciu kopia jest usuwana; jeśli samo cofnięcie zawiedzie, kopia pozostaje, a komunikat wskazuje jej ścieżkę. Nie jest to historia backupów projektów.

Obce skille i ręczne wpisy MCP nie są przejmowane przez Agentbox. Konflikt nazwy z ręcznym wpisem zatrzymuje operację przed zapisem.

## Historia operacji i błędy

`Narzędzia → Historia operacji` pokazuje 100 ostatnich sukcesów i błędów, także z poprzednich uruchomień. Komunikat może zniknąć z dolnej części okna, ale pozostaje w historii; przycisk przy wpisie kopiuje go razem z datą, a `Kopiuj wszystko` całą listę — do zgłoszenia problemu albo notatki.

Historia jest zapisywana w `~/Library/Application Support/Agentbox/operation-log.json` z uprawnieniami 0600 (folder 0700), poza folderem biblioteki. Komunikaty mogą zawierać ścieżki i fragmenty konfiguracji — sprawdź je, zanim wkleisz je komuś. Plik, którego nie da się odczytać, zostaje odłożony obok z dopiskiem `damaged`, a nie nadpisany.

W przypadku błędu synchronizacji:

1. otwórz historię operacji i skopiuj komunikat;
2. sprawdź, czy folder projektu istnieje i jest zapisywalny;
3. usuń konflikt ręcznego wpisu MCP albo zmień nazwę serwera;
4. ponownie otwórz podgląd — Agentbox nie zapisuje planu, który nie przechodzi walidacji.

## Odzyskiwanie

Odzyskiwanie ma wspólne miejsce z resztą backupów w `Ustawienia → Backup i odzyskiwanie`, zamiast osobnej pozycji w pasku bocznym — to jedno pytanie („jak chronię i odzyskuję dane”), nie dwa.

Przed zmianą plików danych Agentbox zachowuje rotacyjne snapshoty w:

```text
<biblioteka>/.agentbox-snapshots/
```

Snapshot zawiera bieżące wersje `catalog.json`, `selections.json`, `projects.local.json`, `mcp.json` i `docs.json`. Zachowywanych jest 10 ostatnich snapshotów oraz najnowszy z każdego z ostatnich 7 dni, więc seria drobnych zmian nie wypycha wczorajszego stanu.

W `Ustawienia → Backup i odzyskiwanie → Snapshoty biblioteki` można wybrać kopię na podstawie daty i przywrócić zapisane w niej pliki. Przywracany `mcp.json` zawiera lokalne wartości MCP — także tokeny — w wersji z chwili snapshotu. Katalog `skills/` nie jest zmieniany. Przed przywróceniem Agentbox tworzy snapshot aktualnego stanu. W terminalu: `agentbox snapshot list` i `agentbox snapshot restore <nazwa> --yes`.

Przywrócony `mcp.json` ma uprawnienia 0600, również jeśli wcześniej go brakowało. Nieudane cofnięcie przywracania lub zapisu ustawień pluginów zgłasza oba błędy i pozostawia prywatną kopię ratunkową pod ścieżką wskazaną w komunikacie. W kopiach tego zapisu plik `restore.json` przyporządkowuje pliki kopii do oryginalnych ścieżek; puste pole `copy` oznacza, że plik wcześniej nie istniał. Kopie nie są szyfrowane i mogą zawierać sekrety — nie publikuj ich.

Przy otwieraniu starej biblioteki Agentbox odzyskuje przypisania skilli, MCP i dokumentów. Zapis definicji MCP lub dokumentu utrwala także te przypisania. Wartości zapisane już w `selections.json`, w tym świadomie puste listy, mają pierwszeństwo przed starym formatem.

### Gdzie leżą kopie

Kopia sprzed zapisu istnieje wyłącznie przez czas trwania jednej synchronizacji, w katalogu tymczasowym, i jest kasowana niezależnie od tego, czy zapis się powiódł. Służy do jednego: cofnięcia zmian, gdy operacja padnie w połowie.

Agentbox nie prowadzi historii kopii w folderach projektów. Nie jest potrzebna, bo biblioteka jest źródłem prawdy, manifesty mówią, co należy do Agentboxa, a stan projektu odtwarza się dwoma ruchami: `Usuń i posprzątaj pliki` (albo `agentbox project unsync`) czyści to, co Agentbox tam zapisał, a ponowna synchronizacja odtwarza to z biblioteki.

W folderze projektu zostają wyłącznie manifesty własności: `.skillbox/mcp-manifest.json` i `.skillbox.json` w każdym katalogu skilli. To małe pliki JSON odpowiadające na pytanie „które wpisy tutaj są moje” — bez nich Agentbox nadpisałby ręcznie dodane skille i serwery.

Wersje do 0.7.0 zostawiały historię kopii w `<projekt>/.skillbox/sync-backups/` i `mcp-backups/`. Przy najbliższej synchronizacji te katalogi są usuwane z repozytorium.

Projekt, w którym nic się nie zmieniło, jest pomijany — nic nie jest zapisywane, a wynik to `Bez zmian`.

Ta część `Ustawienia → Backup i odzyskiwanie` dotyczy wyłącznie biblioteki: snapshotów metadanych i pełnego backupu lokalnego.

### Pełny backup lokalny

Sekcja `Automatyzacja` pokazuje ostatnią udaną pełną kopię. Błąd automatycznego backupu pozostaje widoczny w tej sekcji i historii operacji z bieżącej sesji; nie wyświetla toastu ani okna. Kolejny udany automatyczny backup usuwa ostrzeżenie z sekcji, ale zachowuje wpis błędu w historii. Przy częstym przełączaniu okien kontrola jest ograniczona do jednej próby na pięć minut.

Pełny backup lokalny chroni projekty i wszystkie wartości MCP. Powstaje automatycznie raz dziennie, gdy automatyzacja w `Ustawienia → Backup i odzyskiwanie → Automatyzacja` jest włączona; przycisk `Utwórz teraz` robi to samo na żądanie. Tworzy czytelną kopię w `<biblioteka>/backups/full/<data>/`. Zawiera `catalog.json`, `selections.json`, `projects.local.json`, `mcp.json`, `docs.json`, metadane `backup.json` oraz cały katalog `skills/`. Hasła i tokeny są widoczne lokalnie w `mcp.json`.

Folder `backups/` jest lokalny i nie jest wysyłany przez Agentbox do Gita. Pełny backup nie jest szyfrowany — nie umieszczaj go w chmurze ani repozytorium bez dodatkowego szyfrowania. Zachowywanych jest 14 ostatnich kopii oraz najnowsza z każdego z ostatnich 7 dni; starsze są usuwane automatycznie, więc miejsce na dysku nie rośnie bez końca. Przed przywróceniem Agentbox waliduje wszystkie pliki JSON i katalog skilli, następnie zapisuje aktualny stan w `backups/restore-rollbacks/`. Nieudana operacja automatycznie odtwarza poprzednie dane. Z interfejsu można również usunąć wybraną pełną kopię po potwierdzeniu. Kopia, której `backup.json` nie da się odczytać, nie znika z listy: jest oznaczona jako uszkodzona, z powodem, bez przycisku `Przywróć`, i można ją usunąć. Taka kopia nie liczy się jako ostatni backup, więc automatyzacja utworzy nową. W terminalu: `agentbox backup list`, `create`, `restore <nazwa> --yes` i `delete <nazwa>`.

## Pliki projektu i Git

Agentbox dopisuje generowane konfiguracje MCP oraz `.skillbox/` do lokalnego `.git/info/exclude`. Dotyczy to także projektu położonego głębiej w większym repozytorium (np. `packages/app` w monorepo) — wpisy wskazują wtedy dokładnie folder projektu. Wykluczenia są sprawdzane przy każdej synchronizacji, również gdy pliki są już aktualne, więc repozytorium zainicjalizowane po pierwszej synchronizacji dostaje ochronę przy następnej. Nie usuwa to pliku, który został wcześniej dodany do indeksu Git — dlatego, gdy przypisany serwer ma wartości lokalne (np. token), a docelowy plik (`.mcp.json`, `.codex/config.toml`, `opencode.json(c)`, `.vibe/config.toml`) jest już śledzony przez Git, synchronizacja projektu zatrzymuje się z komunikatem zamiast zapisać sekret do repozytorium. Zamień wartość na `${ZMIENNA}` albo usuń plik z indeksu (`git rm --cached <plik>`). Wygenerowane pliki MCP są zapisywane z uprawnieniami `0600` (tylko właściciel). Po pierwszej synchronizacji sprawdź:

```bash
git status
git ls-files .mcp.json .codex/config.toml opencode.json opencode.jsonc .vibe/config.toml
```

Jeżeli któreś z tych poleceń pokaże plik zawierający sekret, usuń go z indeksu i sprawdź historię repozytorium.
