# Agentbox — instrukcja użytkownika

## Instalacja CLI

Wersja DMG zawiera aplikację oraz polecenie terminalowe. Po przeniesieniu Agentbox do folderu `Aplikacje` otwórz `Ustawienia → Wiersz poleceń (CLI)` i wybierz `Zainstaluj CLI`. Agentbox utworzy dowiązanie `/usr/local/bin/agentbox`; macOS może poprosić o hasło administratora. Symlink wskazuje plik wewnątrz aplikacji, dlatego aktualizacja Agentbox aktualizuje również CLI.

Po instalacji otwórz nowe okno Terminala i wykonaj np. `agentbox project list`. Polecenie `agentbox update --all` sprawdza i pobiera wszystkie dostępne aktualizacje skilli Git do biblioteki. Nie kopiuje ich automatycznie do projektów — użyj potem `agentbox sync project <nazwa>` albo `Synchronizuj wszystko` w GUI. Komenda `agentbox refresh` sprawdza aktualizacje, tworzy pełny backup przed ich przyjęciem, synchronizuje projekty transakcyjnie i aktualizuje zainstalowane pluginy Claude. Pełna lista poleceń znajduje się w [instrukcji CLI](CLI.md).

## Nawigacja

Pasek boczny ma trzy pozycje, odpowiadające dwóm pojęciom: rzeczom, które zbierasz, i miejscom, w które trafiają.

| Sekcja | Co w niej jest |
| --- | --- |
| `Biblioteka` | skille, serwery MCP, dokumenty, pluginy Claude i hooki — jedna lista z przełącznikiem typu, wspólnym wyszukiwaniem i filtrem tagów |
| `Projekty` | ten Mac, foldery nadrzędne i projekty w jednej tabeli; zaznaczony wiersz otwiera się w inspektorze po prawej |
| `Ustawienia` | folder biblioteki, używane narzędzia, aktualizacje, CLI oraz `Backup i odzyskiwanie` |

Menu `Narzędzia` w pasku menu przełącza sekcje (⌘1, ⌘2, ⌘3) i uruchamia najczęstsze akcje: `Sprawdź aktualizacje skilli` (⌘U), `Sprawdź stan projektów` (⌘R), `Synchronizuj wszystkie projekty…` (⌘⇧S), `Odśwież bibliotekę i zsynchronizuj projekty…` (⌘⇧R) i `Historia operacji` (⌘Y). Skróty używają tylko ⌘ i ⇧ — Option z literą wpisuje polskie znaki.

Liczba przy `Biblioteka` w pasku bocznym to aktualizacje skilli i nowe skille w repozytoriach znalezione przy ostatnim sprawdzeniu. Liczba przy `Projekty` w pasku bocznym mówi, ile projektów czeka na synchronizację albo ma problem (pomarańczowa, gdy jest problem: brak folderu albo zablokowana synchronizacja). Szara liczba obok to nowe podfoldery w obserwowanych folderach.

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

`selections.json` odpowiada na jedno pytanie: co trafia w które miejsce. Jeden klucz na miejsce — id projektu albo `global` — a pod nim narzędzia, skille, serwery MCP, dokument i pluginy. Pozostałe pliki trzymają wyłącznie definicje. Wszystkie wartości MCP — także hasła i tokeny — są w `mcp.json` jawnie; chroń folder biblioteki jak plik z hasłami.

## Pierwsze uruchomienie

Pusta biblioteka i pusta lista projektów same podpowiadają pierwszy krok: przyciski dodania skilla z dysku lub z Git, wklejenia konfiguracji MCP i wskazania folderu z repozytoriami.

1. Dodaj skill z lokalnego katalogu albo repozytorium Git.
2. Dodaj projekt; w formularzu wybierz skille, serwery MCP, dokument i pluginy.
3. Dalsze zmiany rób w inspektorze projektu albo zbiorczo na zaznaczonych projektach.
4. Opcjonalnie zaimportuj serwery MCP i przypisz im tagi.
6. W projekcie wybierz `Synchronizuj wszystko`, sprawdź plan zmian i zatwierdź.
7. W `Ustawienia → Backup i odzyskiwanie` włącz automatyczne pełne kopie lokalne lub utwórz kopię ręcznie.

### Dodawanie skilli i grupy

`Dodaj skill → Z folderu na dysku` kopiuje do biblioteki katalog z `SKILL.md`. `Z repozytorium Git` przyjmuje adres i opcjonalny podfolder; każdy znaleziony katalog z `SKILL.md` jest importowany osobno, a kilka adresów można wkleić naraz, po jednym w linii. Link GitHub do konkretnego folderu, np. `https://github.com/anthropics/skills/tree/main/skills/docx`, sam wskazuje repozytorium (`anthropics/skills`), branch (`main`) i podfolder (`skills/docx`).

Lista skilli to tabela pogrupowana po repozytorium — `właściciel/repo`, np. `anthropics/skills` albo `ChromeDevTools/chrome-devtools-mcp`, z wyszarzonym właścicielem — więc repozytoria o tej samej nazwie (np. kilka `skills`) są osobnymi grupami; skille lokalne mają wspólną grupę `Lokalne`. Strzałka przy nagłówku zwija grupę; Agentbox pamięta zwinięte grupy.

### Przypisania z biblioteki

W tabeli skilli kliknij komórkę w kolumnie **Przypisania**. Przy serwerze MCP, dokumencie lub pluginie kliknij nazwę projektu, liczbę projektów albo **Przypisz…**. Możesz wyszukiwać projekty po nazwie lub ścieżce. Wyszukiwanie nie zmienia zaznaczeń.

Opcja **Ten Mac — globalnie** dotyczy skilli, dokumentów i hooków. Jeśli przenosisz skill z Tego Maca do projektu, odznacz ją i zaznacz projekt. **Zapisz** zmienia przypisania w bibliotece razem. Następnie zsynchronizuj projekt i Ten Mac. Przed usunięciem przypisania lub zastąpieniem innego dokumentu Agentbox prosi o potwierdzenie. Projekt i Ten Mac mogą mieć po jednym dokumencie.

Podsumowanie w szczegółach pokazuje zasięg zapisanych przypisań. W oknie wyboru liczy się aktualne zaznaczenie. Katalog współdzielony przez klientów liczy się raz na projekt. Liczba plików MCP uwzględnia włączonych klientów i obsługę serwera w Vibe. Dokładne różnice na dysku pokazuje podgląd synchronizacji.

Kolumny mówią o każdym skillu to, o co zwykle pytasz przed porządkami: `Przypisania` — nazwa projektu lub liczba projektów i osobne oznaczenie `Globalnie` dla Tego Maca, `Użycie 30 dni` — ile razy użył go Claude Code albo Codex (te same logi co `agentbox analyze`, czytane co najwyżej raz na 10 minut), `Tokeny` — ile kosztuje jego opis w każdej sesji, i `Stan` — `Aktualizacja`, `Audyt N` (czerwony przy znalezisku krytycznym), `Uwagi N` z `agentbox lint` i `Brak źródła`. Kliknięcie nagłówka sortuje skille w grupach. Najedź na plakietkę, żeby zobaczyć szczegóły; pełna lista jest w szczegółach skilla, nad jego treścią.

### Wyszukiwanie i tagi

Pole wyszukiwania w `Biblioteka` przeszukuje nazwy, tagi oraz treść — `SKILL.md` skilli i tekst dokumentów. Wiersz znaleziony tylko po treści ma oznaczenie `w treści`. Serwery MCP są wyszukiwane po nazwie i tagach. Biblioteka pamięta ostatnio otwarty rodzaj wpisu (Skille, MCP, Dokumenty, Pluginy).

`Tagi…` obok filtra tagów pokazuje każdy tag z liczbą skilli, serwerów i dokumentów, które go noszą. `Zmień nazwę…` zmienia tag wszędzie naraz, w jednym zapisie ze snapshotem biblioteki. Nazwa, która już istnieje, łączy oba tagi. Projekty wskazują elementy po identyfikatorze, więc zmiana tagu niczego w nich nie przestawia. W terminalu: `agentbox tags` i `agentbox tags rename <stary> <nowy>`.

## Aktualizacje aplikacji

Od wersji 0.3.0 Agentbox używa Sparkle i raz dziennie sprawdza podpisany kanał aktualizacji. W `Ustawienia → Aktualizacje` można osobno włączyć automatyczne sprawdzanie oraz pobieranie, a przycisk `Sprawdź teraz` uruchamia kontrolę ręcznie. To samo polecenie jest dostępne w menu aplikacji.

Numer zainstalowanej wersji i buildu jest stale widoczny na dole paska bocznego. Każde sprawdzenie aktualizacji używa unikalnego parametru URL, dzięki czemu nieaktualna kopia feedu nie jest pobierana z cache.

Każdy obraz aktualizacji jest weryfikowany kluczem EdDSA osadzonym w aplikacji. Prywatny klucz wydawcy pozostaje w macOS Keychain i nie jest przechowywany w repozytorium. Ponieważ wydanie nie ma jeszcze podpisu Developer ID ani notaryzacji Apple, Gatekeeper może wymagać zatwierdzenia aplikacji przez `Otwórz` z menu kontekstowego. Wersję 0.3.0 należy zainstalować ręcznie; mechanizm automatyczny obsłuży następne wydania.

## Podgląd aktualizacji skilli

W `Biblioteka → Skille` kliknij `Sprawdź aktualizacje`. Agentbox pyta najpierw o głowę każdego repozytorium; te, które się nie ruszyły, nie są w ogóle pobierane. Pozostałe pobiera raz i porównuje zawartość poszczególnych skilli, więc commit dotyczący innego skilla albo README repozytorium nie oznacza aktualizacji niezmienionych skilli. To samo sprawdzenie okno robi samo co 12 godzin; liczba przy `Biblioteka` w pasku bocznym to znalezione aktualizacje i nowe skille w repozytoriach. Skrót: `Narzędzia → Sprawdź aktualizacje skilli` (⌘U).

Skill z Git zmieniony w bibliotece — w aplikacji, przez `agentbox edit` albo przejęciem zmian z projektu — nie traci tych zmian przy aktualizacji. Agentbox pobiera rewizję, z której pochodzi kopia w bibliotece, i scala obie strony plik po pliku, jak `git merge`; taka aktualizacja ma w podglądzie plakietkę `Twoje zmiany zachowane`. Te same linie zmienione po obu stronach to konflikt: skill zostaje, jaki był, podgląd wymienia pliki, a `Zastąp wersją ze źródła…` porzuca zmiany z biblioteki i pokazuje wersję z repozytorium (CLI: `agentbox update <skill> --overwrite`).

Podgląd pokazuje też wynik audytu nowej wersji, zanim trafi do biblioteki. Wersja ze znaleziskiem krytycznym ma plakietkę `Audyt: krytyczne` i nie jest zaznaczona — przyjmiesz ją, zaznaczając ją sam (CLI: `--accept-audit`).

Pod aktualizacjami są zmiany w samych repozytoriach. `Nowe w repozytoriach` to skille dodane od ostatniego importu albo aktualizacji — `Dodaj` importuje jeden z nich; skille pominięte przy imporcie nie są tu pokazywane, a przyjęcie aktualizacji zapamiętuje pokazane jako widziane. `Usunięte w repozytoriach` to skille, których folderu repozytorium już nie ma — kopie w bibliotece działają, ale nie dostaną aktualizacji; `Usuń z biblioteki…` przenosi je do kosza. Repozytorium dodane przed 0.55.0 zaczyna być śledzone przy pierwszym sprawdzeniu i do tego czasu niczego tu nie zgłasza.

Zaznacz aktualizacje do przyjęcia i rozwiń zmienione pliki. Podgląd obejmuje dodania, usunięcia, tekstowe różnice, pliki binarne, uprawnienia skryptów i względne dowiązania wewnątrz skilla. `.git`, `.DS_Store` oraz `__pycache__` nie są zasobami skilla — nie są też kopiowane przy imporcie, więc skill leżący w korzeniu repozytorium nie zabiera ze sobą jego `.git` (ani do biblioteki, ani do projektów). Folder wskazany przez dowiązanie symboliczne jest kopiowany do biblioteki w całości, a nie jako dowiązanie. Dowiązania wychodzące poza jego katalog i nieobsługiwane typy plików zatrzymują przygotowanie danego skilla z komunikatem.

Przy każdym skillu widać projekty, które go używają. `Przyjmij wybrane` najpierw tworzy pełny backup, a potem zapisuje dokładnie obejrzane wersje. Nowy commit w repozytorium nie zmienia już otwartego podglądu. Jeśli w międzyczasie zmieniła się kopia biblioteczna albo definicja skilla, zapis zostanie zatrzymany — użyj `Sprawdź ponownie`. Wybrane aktualizacje są zapisywane razem; błąd zapisu przywraca wcześniejsze katalogi. Nieudane cofnięcie jest zgłaszane ze ścieżką zachowanej kopii.

Zwykła aktualizacja nie synchronizuje projektów. `Narzędzia → Odśwież bibliotekę i zsynchronizuj projekty` otwiera ten sam podgląd, a po zatwierdzeniu również synchronizuje projekty. Pominięte aktualizacje zostają na później. W CLI podgląd daje `agentbox update --all --dry-run`; ponowne uruchomienie bez tej flagi sprawdza i przyjmuje bieżące wersje.

## Wartości MCP

Podczas analizy JSON Agentbox pokazuje, jak zapisze każdą zmienną środowiskową i każdy nagłówek. `${NAZWA}` jest odwołaniem do zmiennej systemowej — do plików projektu trafia samo odwołanie. W nagłówku `Authorization` odwołaniem jest postać `Bearer ${NAZWA}`; samo `${NAZWA}` bez `Bearer` zostaje zapisane dosłownie, tak jak je wpisano. Każda inna wartość — także token — jest wartością lokalną: zostaje zapisana w `mcp.json` i trafia wprost do plików projektów, do których serwer jest przypisany. Agentbox nie rozpoznaje sekretów automatycznie.

Obsługiwane transporty to lokalny STDIO oraz zdalne HTTP i SSE. `"type": "sse"` jest zachowywany przy imporcie i zapisywany w `.mcp.json` Claude Code jako `sse`; OpenCode i Codex mają jeden rodzaj serwera zdalnego, więc dla nich SSE wygląda tak samo jak HTTP.

Vibe obsługuje tylko streamable HTTP i nie przekazuje serwerom STDIO zmiennych systemowych (poza podstawowymi, takimi jak `PATH` i `HOME`), a dla HTTP czyta ze zmiennej tylko jeden nagłówek (`Authorization: Bearer ${NAZWA}` albo dowolny inny nagłówek `${NAZWA}`). Serwer, którego Vibe nie umie zapisać (SSE, STDIO ze zmienną systemową albo HTTP z więcej niż jednym nagłówkiem ze zmiennej), jest w Vibe pomijany, a pozostali klienci dostają go normalnie.

Importer przyjmuje zarówno mapę `mcpServers`, jak i pojedynczą definicję, na przykład obiekt zawierający `command`, `args` i `env`. W tym drugim przypadku wpisz nazwę serwera w polu nad przyciskiem „Analizuj” albo zaakceptuj nazwę zaproponowaną z argumentów; `env` nigdy nie jest wtedy traktowane jako osobny serwer. Jeśli macOS wstawi typograficzne cudzysłowy zamiast znaków JSON-a, Agentbox spróbuje je automatycznie poprawić podczas importu.

### Token w zmiennej zamiast w pliku

Domyślnie wartość wpisana w serwerze (np. klucz API) trafia jawnie do plików MCP projektów. `agentbox mcp env <serwer> <klucz>` przenosi wskazaną wartość do `~/.config/agentbox/mcp.env` (0600) i zostawia w bibliotece odwołanie, więc projekty dostają `${KLUCZ}`. Nazwę zmiennej zmienisz przez `--var NAZWA`. Nagłówek `Authorization` musi mieć postać `Bearer <token>`. Żeby klienci widzieli zmienną, dopisz do `~/.zshenv` linię, którą polecenie wypisze. Agentbox nie przenosi niczego sam: to ty decydujesz, co jest sekretem.

### Przenoszenie wartości w oknie

W **Biblioteka → MCP → Szczegóły… → Formularz** kliknij **Do zmiennej…** przy zapisanej wartości zmiennej lub nagłówka. Jeśli edytujesz formularz, najpierw go zapisz i otwórz ponownie. Sprawdź nazwę zmiennej i kliknij **Przenieś**. To odpowiednik `agentbox mcp env`. W trybie `SKILLBOX_HOME` zapis do katalogu użytkownika jest zablokowany.

Przed synchronizacją udostępnij zmienną klientom. Okno sprawdza obecność nazwy w powłoce logowania. Aplikacje uruchomione z Findera mogą mieć inne środowisko. Jeśli po zmianie Vibe przestanie obsługiwać serwer, w oknie zobaczysz ostrzeżenie przed zapisem. Wartości zapisane wcześniej w plikach projektów pozostaną tam do synchronizacji, a w starszych kopiach zapasowych do ich wygaśnięcia.

### Sprawdzanie serwerów

`Biblioteka → MCP → Sprawdź serwery` (CLI: `agentbox mcp check`) sprawdza każdy serwer bez uruchamiania go: czy ustawione są zmienne, do których się odwołuje, czy jego program jest w PATH, czy adres jest poprawny (i czy nie ma w nim klucza), czy jest gdzieś przypisany i czy projekty, które go używają, są zsynchronizowane. Wynik to ikona przy serwerze; najechanie kursorem pokazuje problemy. Okno sprawdza w środowisku powłoki logowania (`zsh -l`), czyli z `PATH` i zmiennymi, które widzą klienci uruchamiani z terminala. W CLI błąd kończy polecenie kodem różnym od zera.

`Sprawdź na żywo` (CLI: `--live`) uruchamia serwery i pyta je o narzędzia: przy serwerze pojawia się liczba narzędzi i tokeny ich definicji, które klient ładuje w każdej sesji. Pierwsza odpowiedź jest zapamiętywana; jeśli serwer później doda, usunie albo zmieni opis narzędzia, sprawdzenie ostrzega. `Przyjmij obecne narzędzia serwerów` (CLI: `--accept-tools`) uznaje nowy stan. Serwer z logowaniem OAuth i serwer SSE są zgłaszane jako błąd sprawdzenia na żywo.

### Wpis o tej samej nazwie w projekcie

Jeśli projekt ma już wpis MCP o nazwie serwera z biblioteki i jest on identyczny z tym, co Agentbox by zapisał, synchronizacja go przejmuje bez zmiany pliku — od tej chwili zarządza nim Agentbox. Wpis inny niż w bibliotece nadal zatrzymuje synchronizację. W `config.toml` Codexa i Vibe wpis poza blokiem Agentboxa zawsze zatrzymuje synchronizację, bo przejęcie wymagałoby przepisania twojego tekstu.

### Dodawanie serwera

`Biblioteka → MCP → Dodaj serwer` ma dwie drogi: `Ręcznie…` otwiera formularz serwera, a `Wklej JSON…` importer konfiguracji. Konfigurację z instrukcji serwera albo od asystenta AI wklej jako JSON — przed zapisem i tak przejdzie przez analizę, wybór serwerów i klasyfikację wartości. Wersje do 0.44.0 miały też kreator AI korzystający z OpenAI; został usunięty w 0.45.0. Klucz, który zapisał w pęku kluczy (usługa `Agentbox`, konto `openai-api-key`), nie jest już używany — usuniesz go w Pęku kluczy albo poleceniem `security delete-generic-password -s Agentbox -a openai-api-key`.

Usunięcie serwera kasuje go z biblioteki razem z jego bezpośrednimi przypisaniami; pliki projektów zmieniają się przy kolejnej synchronizacji.

- `Zmienna systemowa` — Agentbox zapisuje nazwę zmiennej, a wartość ma dostarczyć środowisko procesu klienta AI.
- Każda zwykła wartość, w tym hasło lub token, trafia jawnie do lokalnego `mcp.json` oraz pełnego backupu lokalnego.

Agentbox nie zgaduje, co jest sekretem: wartość w postaci `${NAZWA}` staje się odwołaniem do zmiennej systemowej, a każda inna jest wartością lokalną. Jeśli token ma nie trafić jawnie do `mcp.json`, ustaw go jako zmienną systemową — sam `mcp.json` jest plikiem czytelnym wyłącznie dla właściciela konta (0600), tak samo jak jego kopie w snapshotach i backupach, ale pozostaje nieszyfrowany.

Wartość z `mcp.json` może zostać zapisana jawnie w wynikowym pliku MCP projektu, jeśli format klienta tego wymaga. Przed synchronizacją Agentbox pokazuje pełną treść wynikowych konfiguracji. Preferuj zmienne systemowe, jeśli klient je obsługuje.

Po imporcie `Biblioteka → MCP` → dwuklik na serwerze (albo „…” → `Szczegóły…`) → `JSON` daje pełną konfigurację jednego serwera jako tekst do ręcznej edycji. Formularz i JSON to dwa widoki tego samego szkicu: przełączenie przenosi niezapisane zmiany, a JSON z błędem zostaje otwarty z opisem problemu. Import i edycja JSON sprawdzają typy pól (`command`, `args`, `url`, `env`, `headers`) i odrzucają niepoprawną strukturę ze wskazaniem ścieżki, zamiast zapisywać puste wartości. Wartości są widoczne wprost, bo Agentbox jest lokalną aplikacją dla jednej osoby.

Serwery, dokumenty i pluginy zaznacza się jak skille: kliknięciem, z ⌘ lub ⇧. Gdy zaznaczonych jest kilka, pasek akcji i menu pod prawym przyciskiem myszy mają `Usuń zaznaczone` (przy serwerach i dokumentach także `Dodaj tagi`), a klawisz Delete pyta o usunięcie zaznaczonych. Usunięcie jest jednym zapisem po potwierdzeniu i odłącza elementy od przypisań projektów; z plików projektów znikną przy kolejnej synchronizacji. W terminalu: `agentbox mcp server remove <nazwa…>`, `agentbox docs delete <id…>`, `agentbox plugin remove <nazwa…>`.

Menu przy serwerze ma także `Duplikuj…`. Wpisz własną nową nazwę techniczną, a Agentbox od razu utworzy niezależną kopię 1:1 transportu, URL-a, argumentów, zmiennych, nagłówków, wartości lokalnych i tagów. Kopia nie przejmuje żadnych przypisań do projektów.

## Podgląd i synchronizacja

### Co trafia do projektu i dlaczego

Zaznacz projekt w tabeli — inspektor po prawej (przycisk w pasku narzędzi go pokazuje i chowa) ma dwie zakładki: `Przegląd` i `Wybór`. `Przegląd` pokazuje skille, MCP, dokumenty i pluginy wybrane przez Agentbox oraz stan plików. Wyłączone w bibliotece serwery są widoczne z powodem pominięcia. Widać również elementy, które poprzedni manifest wskazuje do usunięcia. Konflikt nie ukrywa listy przypisań — powód blokady jest pokazany nad nią.

`Definicja…` otwiera wpis biblioteki. Skille mają rozwijane różnice plików. `Przejmij zmiany z projektu…` jest dostępne przy wykrytych lokalnych zmianach, a `Synchronizuj…` w nagłówku inspektora pokazuje wspólny plan, także różnice MCP i dokumentów, zanim cokolwiek zapisze.

`Wybór` to ten sam formularz co przy dodawaniu projektu: zwijane sekcje `Skille`, `Serwery MCP`, `Pluginy Claude` i `Więcej opcji` (dokument i `.gitignore`); klienci są wspólni dla całego Maca. Nagłówek każdej sekcji mówi, ile jest wybrane, więc zwiniętą sekcję widać bez rozwijania; Agentbox pamięta, które są zwinięte. Domyślnie zwinięte jest tylko `Więcej opcji`. Pole `Szukaj skilli i serwerów MCP` zawęża obie listy po nazwie lub tagu (bez polskich znaków i wielkości liter); ukrywa tylko wiersze, więc zaznaczenia zostają, a nagłówki `wybrane N z M` liczą wszystkie. Nic nie zapisuje się do kliknięcia `Zapisz` w przypiętym pasku na dole; `Przywróć` odrzuca zmiany. Niezapisane zaznaczenia zostają, gdy przejdziesz do innej zakładki albo projektu (do zamknięcia aplikacji). `Zapisz` zapisuje tylko to, co zmieniono w formularzu, więc wybór zmieniony w międzyczasie w terminalu zostaje. Każdy projekt ma własny wybór, a dla kilku zaznaczonych naraz otwiera się edycja zbiorcza. Nazwę i folder projektu zmienia `⋯ → Nazwa i folder…`. W terminalu: `agentbox project set <projekt…> …` — kilka nazw to ta sama edycja zbiorcza (opcje w [instrukcji CLI](CLI.md#projekty)).

Stan MCP opisuje wspólny plik konfiguracyjny — zmiana tego pliku nie oznacza, że zmienił się każdy serwer z osobna. Widok nie sprawdza działania serwerów ani zawartości sesji klienta AI. Globalny wybór skilli ma własny wiersz `Ten Mac` na górze tabeli. Odpowiednik tekstowy to `agentbox project explain <nazwa>`.

### Stan projektów

Agentbox obserwuje folder biblioteki, więc zmiana zrobiona poza aplikacją — skill poprawiony w edytorze, `agentbox` uruchomiony w terminalu, przywrócony backup — odświeża okno sama z siebie, bez klikania. W bibliotece każdy skill pokazuje, gdzie trafia: `Używany przez: N projektów` — tylko projekty, które mają go w swoim wyborze. To samo pytanie zadaje potwierdzenie usunięcia skilla, serwera MCP, dokumentu i definicji pluginu, żeby skala usunięcia była widoczna, zanim je potwierdzisz. W terminalu odpowiada `agentbox usage <skill>`.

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

Skill to cały katalog, nie tylko `SKILL.md`: skrypty, szablony i dokumenty pomocnicze są kopiowane do projektów razem z nim, z zachowaniem uprawnień (w tym bitu wykonywalności). W oknie `Nowy skill` wybierasz je przyciskiem `Dodaj skrypty i pliki…`, a do istniejącego skilla lokalnego dodajesz przyciskiem `Dodaj pliki…`. Wybrany folder trafia do skilla pod swoją nazwą, np. `scripts/`; pojedynczy plik ląduje obok `SKILL.md`. Jeśli skill ma już plik lub folder o tej nazwie, Agentbox pyta przed zastąpieniem. `SKILL.md` nie da się podmienić tą drogą, a dowiązanie prowadzące poza skill zatrzymuje operację. To samo działa dla skilli z Git: aktualizacja scali dodane pliki ze zmianami źródła.

Sekcja `Pliki dodatkowe` w szczegółach skilla wymienia wszystko, co skill niesie poza `SKILL.md`, z rozmiarem i oznaczeniem plików wykonywalnych — warto do niej zajrzeć przed przypisaniem cudzego skilla, bo to kod, który agent może uruchomić. `Pokaż w Finderze` otwiera katalog skilla w bibliotece; zmiany wprowadzone tam ręcznie (usunięcie lub edycja pliku) Agentbox wykrywa i oznacza projekty jako nieaktualne. Skill dodany z folderu na dysku jest przy `Aktualizuj` porównywany z tym folderem, więc pliki dodane tylko w bibliotece pojawią się w podglądzie jako usunięcia.

Checkbox przy nagłówku grupy zaznacza wszystkie widoczne w niej skille. Po zaznaczeniu możesz dodać im wspólne tagi albo wybrać `Usuń`; Agentbox prosi o potwierdzenie, usuwa je z biblioteki i odłącza od przypisań projektów. Skille znikną z katalogów projektów przy ich następnej synchronizacji.

Skille pochodzące z Git też można edytować. Aktualizacja nie nadpisuje tych zmian, tylko scala je ze zmianami w repozytorium (zobacz [Podgląd aktualizacji skilli](#podgląd-aktualizacji-skilli)). Skill napisany w Agentboxie pokazuje pod nazwą `Napisany w Agentboxie`, a skill dodany z folderu, którego już nie ma — `Źródło nie istnieje`. Adres repozytorium pod nazwą skilla otwiera się kliknięciem, a prawym przyciskiem można go skopiować (`Kopiuj adres`).

### Pluginy Claude w projekcie

Pluginy, które Claude Code ma zainstalowane w projekcie, są widoczne diagnostycznie na końcu zakładki `Przegląd` (sekcja pojawia się tylko wtedy, gdy coś jest zainstalowane). Ręczną instalację i usuwanie pluginów robi się bezpośrednio w Claude Code (`/plugin`). Agentbox przy synchronizacji zleca instalację zdefiniowanych w bibliotece pluginów samemu Claude Code, aby jego zależności i cache pozostały spójne; przed dodaniem definicji sprawdź źródło, bo plugin może dodawać hooki, serwery MCP oraz programy wykonywalne.

Jeśli plugin ma być używany w wielu projektach, dodaj go raz w `Biblioteka → Pluginy` albo poleceniem `agentbox plugin add <nazwa> <plugin@marketplace> [--marketplace źródło]`; `agentbox project set <projekt> --plugins <nazwy>` wybiera je dla projektu, a `agentbox plugin list` pokazuje, gdzie każda definicja jest używana. Zakres `Projekt` zapisuje aktywację w `.claude/settings.json` (wspólnie z zespołem), a `Tylko ten Mac` — w `.claude/settings.local.json`. W inspektorze projektu, w zakładce `Wybór`, zaznacz definicję w sekcji `Pluginy Claude` i kliknij `Zapisz`. Następne `Synchronizuj` instaluje zaznaczone pluginy przez Claude Code dla tego projektu (`claude plugin install … --scope project` w jego folderze). Sama deklaracja w `.claude/settings.json` — na przykład z repozytorium sklonowanego na innym Macu — nie wystarcza: plugin, którego Claude Code tu nie zainstalował, też zostanie zainstalowany. Synchronizacja niczego nie aktualizuje: plugin raz zainstalowany zostaje w swojej wersji. Nowsze wersje pobiera `Aktualizuj zainstalowane` w `Biblioteka → Pluginy` (dla jednego pluginu: `Aktualizuj w projektach` w menu wiersza), `Odśwież bibliotekę i zsynchronizuj projekty` albo `agentbox plugin update [nazwa…]` / `agentbox refresh`. Agentbox odświeża marketplace i wywołuje `claude plugin update` w folderze każdego projektu, który ma plugin zainstalowany; nowa wersja działa po ponownym uruchomieniu Claude Code. Projekt z zaznaczonym, jeszcze niezainstalowanym pluginem ma na liście plakietkę „do zsynchronizowania”, a podgląd synchronizacji rozróżnia pluginy `Już w projekcie` od tych, które zostaną zainstalowane.

Definicję w bibliotece można poprawić (`Edytuj`) — poprawka obowiązuje wszystkie projekty, które ją mają zaznaczoną — albo usunąć. Usunięcie kasuje definicję i wybór we wszystkich projektach, a wcześniej odinstalowuje plugin (`claude plugin uninstall … --scope … --yes`) z każdego projektu, który go wybrał. Odznaczony w projekcie plugin odinstalowuje najbliższa synchronizacja. Usunięcie projektu z Agentbox też odinstalowuje jego wybrane pluginy, póki folder istnieje — inaczej w `~/.claude/plugins/installed_plugins.json` zostałby wpis, którego po zniknięciu folderu nie da się już usunąć. Agentbox odinstalowuje wyłącznie pluginy ze swoich definicji wybrane w danym projekcie; zainstalowane ręcznie (`/plugin`) zostają. Błąd odinstalowania nie zatrzymuje usunięcia: jest w historii operacji.

Projekty w jednym folderze mają własne wybory pluginów; ten sam wybór dla kilku ustawisz edycją zbiorczą. Sekcja `Pluginy Claude` jest też w formularzu nowego projektu.

Jeśli instalacja pluginu nie powiedzie się w trakcie synchronizacji, Agentbox przywraca `.claude/settings.json` i `.claude/settings.local.json` do stanu sprzed niej, więc projekt nie zostaje z połową wybranych pluginów.

W `Biblioteka → Skille` ikona odświeżania najpierw tylko sprawdza dostępne rewizje. Gdy je znajdzie, obok pojawia się pomarańczowy przycisk `Aktualizuj <liczba>` — pobiera wszystkie wykryte aktualizacje do biblioteki. Nie synchronizuje on automatycznie projektów; po aktualizacji użyj `Synchronizuj` dla wybranego projektu albo `Synchronizuj wszystkie projekty`.

Jeżeli chcesz wykonać cały proces jednym kliknięciem, użyj `Narzędzia → Odśwież bibliotekę i zsynchronizuj projekty`. To odpowiednik `agentbox refresh`: sprawdza i pobiera aktualizacje skilli, tworzy pełny backup lokalny, a następnie transakcyjnie synchronizuje wszystkie projekty i aktualizuje zainstalowane pluginy Claude. Wynik, także błędy poszczególnych projektów, zostaje w historii operacji.

### Hooki

Hook to komenda, którą Claude Code albo Codex uruchamia przy zdarzeniu sesji, na przykład po edycji pliku (`PostToolUse`) albo na końcu odpowiedzi (`Stop`). Hooki dodajesz w `Biblioteka → Hooki` przyciskiem `Dodaj hook`. Hook ma:

- nazwę z liter, cyfr, `_` i `-`;
- zdarzenie;
- opcjonalny matcher, np. `Bash` albo `Edit|Write`;
- komendę;
- opcjonalny limit czasu w sekundach;
- klientów: Claude Code, Codex albo obu.

Lista zdarzeń w formularzu zaznacza te, które zna tylko jeden klient. Zdarzenia, którego wybrany klient nie zna, nie da się zapisać, bo taki wpis mógłby unieważnić cały plik hooków klienta. Pełną listę wypisuje `agentbox hook events`. OpenCode i Mistral Vibe nie dostają hooków.

Hook przypisujesz jak skill: przyciskiem przypisań w bibliotece albo w inspektorze projektu, w sekcji `Hooki` zakładki `Wybór`. Może trafić też do Tego Maca. Synchronizacja zapisuje go do:

| Miejsce | Claude Code | Codex |
|---|---|---|
| Projekt | `.claude/settings.local.json` | `.codex/hooks.json` |
| Ten Mac | `~/.claude/settings.json` | `~/.codex/hooks.json` |

W projekcie Agentbox używa `settings.local.json`, a nie `settings.json`, żeby hooki z biblioteki nie trafiały do ustawień wspólnych z zespołem. Oba pliki projektu dopisuje też do `.git/info/exclude`.

Agentbox zmienia wyłącznie wpisy, które sam zapisał. Rejestruje je w `.skillbox/hooks-manifest.json` projektu, a dla Tego Maca w `~/.claude/.skillbox/` i `~/.codex/.skillbox/`. Pozostałe klucze pliku (uprawnienia, pluginy, model) i Twoje własne hooki zostają bez zmian. Jeśli w pliku jest już dokładnie taki sam wpis jak w bibliotece, Agentbox go przejmuje zamiast dopisywać drugi. Plik, w którym zostałyby tylko hooki Agentboxa, jest usuwany razem z ostatnim z nich.

Jeśli zmienisz hook Agentboxa w pliku projektu, synchronizacja się zatrzyma, tak jak przy skillu albo wpisie MCP. Możesz wtedy przenieść zmianę do biblioteki (`Edytuj…`) albo wybrać `Nadpisz te zmiany wersją z biblioteki`. Na Tym Macu podgląd ostrzega o takim hooku, a synchronizacja go nadpisuje, tak jak skill w katalogu użytkownika. Plik, który nie jest poprawnym JSON-em, zatrzymuje synchronizację i zostaje bez zmian.

Podgląd synchronizacji pokazuje hooki dodawane, aktualizowane i usuwane oraz różnicę w pliku. Poprzednia wersja każdego zmienionego pliku trafia do `backups/mcp/` (zobacz [Kopie plików MCP](#kopie-plików-mcp)). Usunięcie hooka z biblioteki usuwa go z wyborów, a z plików klientów zdejmuje go następna synchronizacja każdego miejsca.

Przycisk `Sprawdź komendy` w `Biblioteka → Hooki` (CLI: `agentbox hook check`) sprawdza, czy program każdego hooka istnieje, bez uruchamiania go. Komendy w `PATH` szuka w środowisku powłoki logowania, czyli tak, jak widzą je klienci uruchomieni z terminala. Skrypt podany względem projektu, np. `"$CLAUDE_PROJECT_DIR"/.claude/hooks/lint.sh`, sprawdza w każdym projekcie, który wybrał hook. Przy wierszu pojawia się ikona wyniku, a po najechaniu widać szczegóły. Hook z brakującym programem psuje się przy każdym zdarzeniu bez żadnego komunikatu, więc warto go sprawdzić po dodaniu.

Claude Code uruchamia hooki projektu dopiero po zaakceptowaniu zaufania do jego folderu. Codex pyta o zgodę na każdy nowy lub zmieniony hook w `/hooks`. Agentbox nie zatwierdza hooków za użytkownika.

### Przejmowanie skilli i zmian z projektu

`⋯ → Przejmij z projektu…` pokazuje dwie rzeczy naraz i przenosi je do biblioteki jedną decyzją.

**Zmienione w tym projekcie** to zarządzane skille, które zmieniły się w folderze projektu po ostatniej synchronizacji — czyli poprawki zrobione tam, gdzie pracujesz, z otwartym klientem. Przejęcie zastępuje kopię biblioteczną wersją z projektu i odznacza skill jako nowszy, więc pozostałe projekty dostaną tę poprawkę przy swojej synchronizacji, a projekt, z którego pochodzi, od razu jest zgodny z biblioteką. Agentbox pokazuje tu wyłącznie sytuację jednoznaczną: jeśli kopia w bibliotece też się zmieniła — w aplikacji, w terminalu albo bezpośrednio w edytorze — nie da się rozstrzygnąć automatycznie, która wersja jest właściwa; taka zmiana nie jest na liście, ale nadal zatrzymuje synchronizację (zobacz niżej). Jeśli biblioteka albo projekt zmieni się po otwarciu listy, przejęcie odmówi zapisu i poprosi o odświeżenie. Nieudane przejęcie przywraca wszystkie katalogi i metadane biblioteki. Dwa projekty, które zmieniły ten sam skill inaczej, zatrzymują operację z nazwami obu — wybierz jeden z nich. Skill pochodzący z Git ma plakietkę `z Git`: przejęta zmiana zostaje przy aktualizacji, scalona ze zmianami w repozytorium. To samo w terminalu daje `agentbox project adopt-changes <nazwa> [--yes]`.

**Nieznane bibliotece** to ręcznie napisane katalogi ze `SKILL.md`, których biblioteka jeszcze nie ma.

Jeśli w projekcie leży ręcznie napisany katalog ze `SKILL.md`, którego nie ma w bibliotece, wybierz `⋯ → Przejmij z projektu…`. Agentbox skopiuje wskazane katalogi do biblioteki jako skille lokalne — nic nie znika z projektu. To jest sposób na odblokowanie projektu ze statusem `Zablokowany` bez kasowania własnej pracy. Przejęty skill można od razu przypisać do projektów — także tego, z którego pochodzi: jego katalog jest identyczny z kopią biblioteczną, więc pierwsza synchronizacja przejmuje go pod zarząd Agentbox zamiast zgłaszać konflikt.

### Zmiany zrobione w projekcie nie są nadpisywane

Gdy zarządzany skill, wpis MCP albo `AGENTS.md` zmienił się w projekcie od ostatniej synchronizacji, Agentbox go nie nadpisze ani nie usunie. Projekt ma stan `Zablokowany` z listą zmian, a `Synchronizuj…` w podglądzie pokazuje je nad planem. Możesz:

1. **zachować skill** — `Przejmij z projektu…` kopiuje go do biblioteki;
2. **zachować zmianę MCP** — przenieś ją do serwera w bibliotece; gdy oba są takie same, blokada znika;
3. **odrzucić zmiany** — zaznacz w podglądzie `Nadpisz te zmiany wersją z biblioteki` (CLI: `agentbox sync project <nazwa> --overwrite`). `AGENTS.md` odblokowuje przeniesienie zmiany do dokumentu albo usunięcie pliku.

Nie blokuje to, przy czym nic nie ginie: kopia identyczna z biblioteką, usunięty katalog albo wpis, inne formatowanie JSON, własne wpisy MCP obok i `__pycache__` po uruchomieniu skryptu. Agentbox rozpoznaje zmianę po skrócie zapisanym przy ostatniej synchronizacji, więc projekt zsynchronizowany ostatnio wersją do 0.50.0 chroni wpisy MCP od pierwszej synchronizacji nową wersją. Zmiana folderu projektu też nie usuwa zmienionych kopii ze starego folderu; jawne `Usuń i posprzątaj pliki` usuwa je.

### Skille, których Agentbox nie zarządza

Agentbox usuwa i zastępuje wyłącznie katalogi wymienione w swoim manifeście `.skillbox.json`. Jeśli w katalogu docelowym leży katalog skilla o tej samej nazwie, którego w manifeście nie ma — na przykład skill napisany ręcznie w projekcie — synchronizacja zatrzymuje się z komunikatem `Konflikt skilla` i nie zapisuje niczego. Usuń ten katalog albo zmień nazwę skilla w bibliotece, jeśli ma go zastąpić. Ta sama zasada chroni ręcznie dodane serwery MCP oraz ręcznie napisany `AGENTS.md` — z jednym wyjątkiem: plik identyczny bajt w bajt z treścią przypisanego dokumentu jest przejmowany bez pytania, zamiast blokować synchronizację. Pliku `CLAUDE.md` Agentbox nie zapisuje — zobacz [Wybór dokumentu w projekcie](#wybór-dokumentu-w-projekcie).

### Wynik synchronizacji wszystkich projektów

`Synchronizuj wszystkie projekty` najpierw liczy plan dla wszystkich projektów i dopiero potem zapisuje. Każdy projekt jest zapisywany transakcyjnie, z własnym backupem. Projekty bez folderu są pomijane i wymienione nad planem — wcześniej jeden taki projekt zatrzymywał synchronizację wszystkich pozostałych. Projekt zablokowany — konfliktem albo zmianą zrobioną w projekcie — jest pomijany z podanym powodem, a pozostałe się synchronizują. Błąd zapisu zatrzymuje serię. Okno pokazuje wynik dla każdego projektu osobno: zsynchronizowany, zablokowany, cofnięty do stanu sprzed zmiany albo pominięty po błędzie. Dzięki temu po błędzie zawsze wiadomo, które projekty zostały zmienione.

Przy dłuższej serii nie trzeba zgadywać, ile jeszcze zostało: w trakcie operacji okno pokazuje pasek postępu z licznikiem `3/30` i nazwą projektu, na którym Agentbox właśnie pracuje. Licznik przechodzi dwie fazy — `Sprawdzam <projekt>`, czyli liczenie planu, a potem `Synchronizuję <projekt>`, czyli zapis — więc widać też, na którym etapie serii jest operacja. To samo dotyczy `Odśwież bibliotekę i zsynchronizuj projekty`. `Sprawdź stan` pokazuje swój licznik obok listy projektów, bez przesłaniania okna. Gdy serię uruchamiasz z okna `Synchronizacja wszystkich projektów`, pasek widać w tym oknie — nie trzeba go zamykać, żeby zobaczyć postęp.

### Gdzie trafiają pliki

| Narzędzie | Skille w projekcie | MCP w projekcie |
|---|---|---|
| Claude Code | `.claude/skills/` | `.mcp.json` |
| Codex | `.agents/skills/` | `.codex/config.toml` |
| OpenCode | `.agents/skills/` | istniejący `opencode.jsonc` lub nowy `opencode.json` |
| Mistral Vibe | `.agents/skills/` | `.vibe/config.toml` |

Codex, OpenCode i Vibe czytają wspólny folder `.agents/skills`, więc projekt ma dwie kopie skilla zamiast czterech. Wersje do 0.50.0 zapisywały osobne kopie w `.codex/skills`, `.opencode/skills` i `.vibe/skills`; pierwsza synchronizacja usuwa z nich to, co wymienia manifest Agentboxa, a własne skille zostawia. Jeśli repozytorium ignoruje któryś z dotychczasowych folderów skilli, Agentbox dopisuje `.agents/skills/` do lokalnego `.git/info/exclude`, żeby skille nie trafiły do commita; repozytorium, które trzyma skille w Git, zostaje bez zmian.

Dokument ląduje jako `AGENTS.md` w katalogu głównym projektu. W pliku `opencode.jsonc` podmieniany jest tylko zarządzany klucz `mcp`; komentarze i pozostałe klucze zostają bez zmian.

### OAuth

Serwer logujący się przez OAuth zapisuje się w Agentbox tylko jako URL. Logowanie przez przeglądarkę wykonuje Claude Code, Codex albo OpenCode; token zostaje w magazynie klienta, nie w Agentbox, i synchronizacja go nie nadpisuje. Każde narzędzie uwierzytelnia się osobno. Vibe potrzebuje osobnego bloku OAuth, którego Agentbox nie zapisuje — taki serwer dodaj w Vibe poleceniem `vibe mcp add <url>`.

### Wybór MCP w projekcie

Serwery MCP wybiera się tak samo jak skille: pojedynczo, z listy. Projekt może korzystać równocześnie z dowolnej liczby serwerów. Tagi na serwerach służą do filtrowania listy i do jednorazowego `Zaznacz wszystkie z tagiem` — nie są zapisywane w wyborze projektu, więc nowy serwer z tym tagiem nie trafi do projektu sam.

Tagi dodaje się w szczegółach serwera MCP. Menu `Używane tagi` pokazuje istniejące wartości, co pomaga zachować jednolite nazwy. To samo menu jest dostępne podczas tagowania pojedynczych i wielu skilli. Wielkość liter nie ma znaczenia — tagi są zapisywane małymi literami, a `SEO` i `seo` to ten sam tag. Biblioteka ze starymi przypisaniami presetów (usuniętych jako funkcja w 0.3.1) migruje je automatycznie do bezpośredniego wyboru serwerów przy pierwszym otwarciu — bez utraty przypisań i bez żadnej akcji ze strony użytkownika.

### Wybór dokumentu w projekcie

Dokument wybiera się wprost z listy — jeden na projekt, bo `AGENTS.md` ma tylko jedną treść. Przypisanie dwóch dokumentów naraz jest odrzucane komunikatem `Konflikt dokumentu`, zamiast wybierać dowolny z nich.

Zsynchronizowany dokument ląduje jako `AGENTS.md` w katalogu głównym projektu. Czytają go wszyscy klienci, także Claude Code (od wersji 2.1.277). Pliku `CLAUDE.md` Agentbox nie zapisuje. Wersje do 0.50.0 generowały w nim import `@AGENTS.md`; pierwsza synchronizacja usuwa dokładnie to, co wygenerowały — cały plik, jeśli zawiera tylko import, albo sam dopisany blok — i potem już go nie rusza.

Claude Code pomija `AGENTS.md`, gdy w folderze projektu albo wyżej jest `CLAUDE.md`, `.claude/CLAUDE.md` lub `CLAUDE.local.md` (globalny `~/.claude/CLAUDE.md` się nie liczy). W takim projekcie dopisz wiersz `@AGENTS.md` do własnego `CLAUDE.md` — Agentbox go zostawi. Co Claude Code wczytał, pokazuje jego polecenie `/memory`.

Jeśli `AGENTS.md` został zmieniony w projekcie od ostatniej synchronizacji (np. agent coś do niego dopisał), Agentbox go nie nadpisze ani nie usunie: projekt pokazuje się jako zablokowany, dopóki nie przeniesiesz zmiany do dokumentu w bibliotece albo nie usuniesz pliku.

### Wykluczenia w projekcie

Wybór projektu to zwykła lista zaznaczonych elementów — nie ma ukrytej drugiej listy z tagów ani wykluczeń. `Zaznacz wszystkie z tagiem` w formularzu zaznacza pasujące skille albo serwery raz, bez zapamiętywania tagu: później dodany element z tym tagiem nie trafi do projektu sam. Aby dodać ten sam nowy skill kilku projektom, zaznacz je i użyj edycji zbiorczej.

### Usuwanie projektu i sprzątanie plików

Usunięcie projektu daje dwie możliwości. `Usuń tylko z Agentbox` zostawia folder projektu nietknięty. `Usuń i posprzątaj pliki w projekcie` dodatkowo kasuje katalogi skilli, wpisy MCP i dokument `AGENTS.md` wymienione w manifestach Agentbox — wyłącznie je. Plik konfiguracyjny, który w całości pochodził z Agentbox, znika razem z wpisami; ręcznie dodane skille, serwery MCP i pliki dokumentów zostają. Przed sprzątaniem powstaje tymczasowa kopia do cofnięcia operacji w razie błędu. Po sukcesie jest usuwana; nie trafia na listę odzyskiwania. Aby odtworzyć pliki z biblioteki, dodaj projekt ponownie, wybierz jego konfigurację i zsynchronizuj. Ręcznych zmian w usuniętych kopiach projektu nie odtwarza ponowna synchronizacja.

Zmiana folderu projektu w `⋯ → Nazwa i folder…` najpierw sprząta pliki Agentbox w starym folderze, a dopiero potem zapisuje nową ścieżkę. Skille i wpisy MCP zmienione w starym folderze zatrzymują ją. Jeśli stary folder już nie istnieje (został przeniesiony), nie ma czego sprzątać — pliki przeniosły się razem z nim.

Pliki i manifesty powstają tylko wtedy, gdy projekt ma co synchronizować — projekt bez wybranych skilli, serwerów MCP i dokumentu pozostaje nietknięty.

### Ochrona przez .gitignore projektu

W zakładce `Wybór`, w sekcji `Więcej opcji`, można włączyć `Dopisuj wygenerowane pliki MCP do .gitignore projektu`. `.git/info/exclude`, którego Agentbox używa domyślnie, chroni tylko ten jeden klon — kolega z zespołu, który sklonuje repozytorium, nie jest chroniony wcale. `.gitignore` jedzie z repozytorium, więc obejmuje wszystkich. Agentbox dopisuje wyłącznie własny, oznaczony blok i nigdy nie usuwa istniejących wpisów. Opcja jest domyślnie włączona dla nowych projektów i wyłączona dla tych utworzonych wcześniej.

### Skille i dokument globalny

Wiersz `Ten Mac` na górze tabeli `Projekty` synchronizuje wybrane skille i jeden dokument do katalogów użytkownika, a nie do projektu. Są wtedy widoczne we wszystkich sesjach danego klienta. Skille trafiają do:

- Claude Code — `~/.claude/skills`,
- Codex — `~/.codex/skills`,
- OpenCode — `~/.config/opencode/skills`,
- Mistral Vibe — `~/.vibe/skills`.

Dokument wybrany w sekcji `Dokument` trafia w całości do pliku instrukcji użytkownika każdego zaznaczonego klienta:

- Claude Code — `~/.claude/CLAUDE.md` (tam Claude Code nie czyta `AGENTS.md`, więc dokument trafia do tego pliku w całości),
- Codex — `~/.codex/AGENTS.md`,
- OpenCode — `~/.config/opencode/AGENTS.md`,
- Mistral Vibe — `~/.vibe/AGENTS.md`.

Plik w projekcie (`AGENTS.md`, `CLAUDE.md`) nadal działa obok niego — klienci wczytują oba, a przy sprzecznych zasadach zwykle wygrywa ten bliższy projektu. Obowiązują te same reguły co w projekcie: pasować może tylko jeden dokument, własny plik o innej treści zatrzymuje synchronizację z komunikatem `Konflikt dokumentu` (pusty plik jest przejmowany), a odznaczenie dokumentu usuwa wyłącznie plik zapisany przez Agentbox. Obok każdego pliku powstaje manifest `.skillbox/docs-manifest.json` (np. `~/.codex/.skillbox/`). Skille i dokumenty są zapisywane razem: błąd przy którymkolwiek pliku cofa wszystkie wcześniejsze zmiany tej synchronizacji.

Hooki przypisane do Tego Maca trafiają do `~/.claude/settings.json` i `~/.codex/hooks.json` (zobacz [Hooki](#hooki)) i są zapisywane w tej samej transakcji co skille i dokument.

Zaznacz wiersz `Ten Mac`, a w inspektorze skille, dokument i hooki. Kolumna `Stan` pokazuje, czy katalogi użytkownika odpowiadają wyborowi. `Podgląd` w inspektorze na bieżąco pokazuje planowane dodania, aktualizacje i usunięcia, `Zapisz` zapamiętuje wybór w `selections.json` pod kluczem `global`, a `Synchronizuj` (albo `Zapisz i synchronizuj`) zapisuje zmiany na dysku. Odznaczenie skilla usuwa go z katalogu użytkownika przy kolejnej synchronizacji — również tutaj usuwane są wyłącznie katalogi z manifestu Agentbox.

Skill poprawiony wprost w katalogu użytkownika, np. w `~/.claude/skills/<skill>`, synchronizacja zastąpiłaby wersją z biblioteki. Dlatego `Podgląd` wymienia go jako zmianę w kopii, a przycisk `Przejmij zmiany do biblioteki…` (po potwierdzeniu) kopiuje tę wersję do biblioteki — tak jak `Przejmij z projektu…` w projekcie. W CLI: `agentbox global adopt-changes` wypisuje takie skille, a z `--yes` je przejmuje; `agentbox sync global --dry-run` dopisuje ostrzeżenie `!` przy każdym z nich. Skill z Git też można przejąć — aktualizacja scali tę zmianę ze źródłem. Klient, którego kopie już odpowiadają bibliotece, nie jest przepisywany przy synchronizacji.

### Używane narzędzia

`Ustawienia → Ogólne → Używane narzędzia` wybiera klientów, z których korzystasz na tym Macu; co najmniej jeden musi zostać włączony. To jedno ustawienie decyduje o wszystkich projektach i o Tym Macu — nie ma osobnego wyboru narzędzi w projekcie ani w folderze. Synchronizacja pomija wyłączonych całkowicie: niczego dla nich nie zapisuje i niczego nie usuwa, także w katalogach użytkownika. Po ponownym włączeniu klient wraca do synchronizacji z tym samym wyborem.

Przy wyłączaniu Agentbox pyta, czy usunąć pliki tego narzędzia z projektów. `Wyłącz i usuń jego pliki z projektów` usuwa skille i wpisy MCP zapisane przez Agentbox — także tokeny, których po wyłączeniu nic by już nie odświeżało. `Tylko wyłącz` je zostawia; później usuniesz je przyciskiem `Usuń pliki wyłączonych narzędzi z projektów…`. Folder, z którego korzysta inne włączone narzędzie (np. `.agents/skills`), zostaje, tak samo katalogi użytkownika. Każdy projekt jest sprzątany transakcyjnie, a projekt ze zmianami zrobionymi na miejscu zostaje nietknięty i jest wymieniony w błędzie. W CLI: `agentbox tools set claude,codex --clean` albo samo `agentbox tools --clean`.

`Usuń i posprzątaj pliki` w projekcie usuwa pliki wszystkich klientów, także wyłączonych.

### Mistral Vibe

Skille trafiają do wspólnego `.agents/skills/`, a serwery MCP do bloku `[[mcp_servers]]` na końcu `.vibe/config.toml`; pozostałe ustawienia w tym pliku zostają bez zmian. Vibe czyta foldery `.vibe/` i `.agents/` projektu tylko wtedy, gdy folder jest zaufany. Zaufane foldery Vibe trzyma w `~/.vibe/trusted_folders.toml`, a `vibe --trust` ufa folderowi na jedno uruchomienie. Serwery z projektu łączą się z serwerami z `~/.vibe/config.toml` po nazwie: serwer o tej samej nazwie zastępuje globalny, a pozostałe globalne działają dalej. Vibe jest włączany razem z pozostałymi klientami w `Ustawienia → Używane narzędzia`, więc po aktualizacji dostaje `.vibe/` także w projektach, które go wcześniej nie miały. Vibe wyraża mniej niż pozostałe klienty: nie przekazuje serwerom stdio zmiennych systemowych, czyta jeden nagłówek HTTP i nie obsługuje SSE. Taki serwer jest pomijany tylko w Vibe — reszta klientów dostaje go normalnie. Własny serwer o nazwie przypisanego serwera zatrzymuje synchronizację, tak jak w innych klientach. Serwer logujący się przez OAuth dodaj w samym Vibe (`vibe mcp add <url>`), a nie przypisuj go w Agentbox do projektu z Vibe: wpis z projektu nie ma danych logowania, a zastąpiłby globalny wpis o tej samej nazwie.

### Dodawanie wielu projektów

W sekcji `Projekty` wybierz `Dodaj wiele`, a następnie wskaż folder nadrzędny. Agentbox pokaże jego bezpośrednie, nieukryte podfoldery. Zaznacz projekty i ustaw wybór, który dostanie każdy z nich: skille, serwery MCP, dokument, pluginy i ustawienie `.gitignore`. Podfolder zapisany już jako projekt jest oznaczony i nie można dodać go ponownie.

Folder nadrzędny jest **grupą na liście projektów** i miejscem, w którym Agentbox wypatruje nowych podfolderów. Nie przechowuje własnego wyboru: każdy projekt dostaje kopię formularza i od tej chwili ma własne ustawienia. Zmianę w kilku projektach naraz robi się edycją zbiorczą.

### Edycja zbiorcza projektów

Zaznacz kilka projektów w liście (klik, ⌘, ⇧, ⌘A) i wybierz w pasku zaznaczenia `Zmień wybór…`. Formularz pokazuje zaznaczone to, co mają **wszystkie** wybrane projekty. Zaznaczenie skilla, serwera albo pluginu dodaje go do każdego z nich, a odznaczenie usuwa go z każdego; resztę wyboru każdy projekt zachowuje. Dokument zmienia się tylko wtedy, gdy wybierzesz inny, a `.gitignore` — tylko gdy przełączysz pole (projekty z różnym ustawieniem zostają bez zmian, dopóki go nie ruszysz). Zapis jest jeden, ze snapshotem biblioteki, a pliki projektów zmienia dopiero synchronizacja z podglądem. To zastępuje dawne dziedziczenie z folderu: zmiana jest widoczna w formularzu, a nie ukryta w osobnym rekordzie folderu. Prawy przycisk myszy na zaznaczeniu daje tę samą akcję. W terminalu to samo robi `agentbox project set <projekt…> --add-skills … --remove-skills …`.

### Folder jako grupa

Folder nadrzędny otwiera dwuklik na nagłówku grupy, `⋯ → Folder…` albo przycisk w inspektorze zaznaczonej grupy. Można w nim zmienić nazwę i wyłączyć pytanie o nowe podfoldery. `Przestań grupować…` usuwa tylko grupę i obserwowanie — projekty zostają z własnymi ustawieniami i nic nie zmienia się w ich plikach.

### Nowe podfoldery

Folder nadrzędny z włączoną opcją `Pytaj, gdy w tym folderze pojawi się nowy podfolder` jest sprawdzany:

- przy uruchomieniu aplikacji,
- po każdym powrocie do Agentbox z innej aplikacji — repozytoria klonuje się w terminalu, więc nowy podfolder czeka już po przełączeniu okna,
- po każdej zmianie danych w aplikacji,
- na żądanie, przyciskiem `Sprawdź stan` w sekcji `Projekty`.

Wykrywanie jest własnością folderu nadrzędnego, nie listy projektów: dopóki folder nie istnieje, nie ma czego skanować. Nowy podfolder dostaje pusty wybór — dodaj mu skille i serwery pojedynczo albo edycją zbiorczą.

Podfoldery, które leżą w folderze w chwili jego tworzenia i nie stają się projektami, są uznawane za znane — odznaczenie podfolderu przy dodawaniu jest odpowiedzią, a nie odłożonym pytaniem. Wyłącza to opcja `Pytaj tylko o podfoldery, które pojawią się od teraz`, a `Przywróć pominięte` w ustawieniach folderu przywraca je wszystkie.

Nowy podfolder — na przykład świeżo sklonowane repozytorium — pojawia się jako baner nad listą projektów, a liczba wykrytych folderów jest widoczna jako plakietka przy `Projekty` w menu bocznym. `Przejrzyj…` otwiera listę wykrytych folderów, w której można:

- `Dodaj i synchronizuj…` — dodaje projekty i otwiera podgląd synchronizacji z dokładnymi ścieżkami i zmianami; nic nie trafia do projektów przed jego zatwierdzeniem (ten sam przycisk jest na banerze),
- `Dodaj bez synchronizacji` — dodaje projekty i zostawia synchronizację na później,
- `Pomijaj zaznaczone` — zapamiętuje odmowę, więc Agentbox nie zapyta o te foldery ponownie,
- `Później` — zostawia pytanie na następny raz.

Usunięcie projektu należącego do obserwowanego folderu jest traktowane jak odmowa: jego podfolder nie wraca jako propozycja. Listę pominiętych folderów czyści przycisk `Przywróć pominięte` w ustawieniach folderu.

Lista projektów grupuje projekty według folderu nadrzędnego, a pozostałe — według ich bezpośredniego folderu — i pokazuje pełną ścieżkę grupy. Nagłówek zwija pojedynczą grupę, a `Więcej → Rozwiń/Zwiń wszystko` wszystkie naraz; Agentbox pamięta zwinięte grupy po ponownym uruchomieniu. Nagłówek grupy pokazuje, ile jej projektów czeka na synchronizację i ile ma problem, a `⋯ → Synchronizuj grupę…` otwiera ten sam podgląd co synchronizacja wszystkich. Przycisk `Synchronizuj` pojawia się w wierszu tylko wtedy, gdy projekt ma zmiany do zapisania; aktualne wiersze mają sam status i menu `⋯`. Projekty bez folderu są w nim pomijane.

W grupie najpierw stoją projekty wymagające uwagi (zablokowane, bez folderu, do synchronizacji), potem pozostałe alfabetycznie. Przycisk `Synchronizuj` jest niebieski tylko przy projektach, które mają coś do zapisania.

Pole wyszukiwania w pasku okna filtruje projekty po nazwie i ścieżce, a przełącznik `Wszystkie · Do synchronizacji · Problemy` z liczbami zostawia tylko projekty w danym stanie. Podczas szukania i filtrowania grupy są rozwinięte, a te bez pasujących projektów — ukryte.

Projekty to tabela z kolumnami `Projekt`, `Stan` i `Akcje` — szerokość kolumn można zmieniać. Zaznacza się je jak pliki w Finderze: kliknięciem, z ⌘ lub ⇧, ⌘A albo strzałkami; zaznaczenie grupy oznacza jej widoczne projekty. Dwuklik albo Return otwiera konfigurację projektu (przy grupie — ustawienia folderu), a klawisz Delete pyta o usunięcie zaznaczonych. Gdy zaznaczonych jest kilka projektów, pasek akcji zamienia się na pasek zaznaczenia: `Synchronizuj` (z podglądem, pomija projekty bez folderu), `Zmień wybór…` (dodaje i usuwa zaznaczone elementy we wszystkich, jednym zapisem) i `Usuń` (te same dwie opcje co przy pojedynczym projekcie, jednym zapisem). Prawy przycisk myszy na kilku zaznaczonych wierszach pokazuje te same akcje, a na jednym — menu tego projektu albo grupy, takie samo jak pod „…”. Przycisk `Synchronizuj wszystkie projekty` tworzy wspólny podgląd całej listy przed pierwszym zapisem. Następnie synchronizuje projekty kolejno; każdy z nich zachowuje własny backup, transakcyjny zapis skilli i MCP oraz rollback w razie błędu.

Podgląd projektu pokazuje osobno dla każdego klienta — Claude, Codex, OpenCode i Vibe:

- docelowy katalog skilli;
- skille dodawane, ponownie zapisywane i usuwane;
- serwery MCP dodawane i usuwane;
- `Co się zmieni w pliku` — różnicę między tym, co leży na dysku, a tym, co zostanie zapisane, linia po linii; niezmieniona część długiego pliku jest zwinięta, a plik o już właściwej treści mówi wprost, że nic nie zostanie zapisane;
- `Cała treść po zapisie` — pełną wynikową treść pliku.

Synchronizacja skilli i MCP jest jedną operacją. Przed zapisem Agentbox tworzy tymczasową kopię zarządzanych katalogów i plików. Jeśli którykolwiek etap zakończy się błędem, wcześniejsze zmiany tej operacji są wycofywane. Po sukcesie lub udanym cofnięciu kopia jest usuwana; jeśli samo cofnięcie zawiedzie, kopia pozostaje, a komunikat wskazuje jej ścieżkę. Nie jest to historia backupów projektów.

Obce skille i ręczne wpisy MCP nie są przejmowane przez Agentbox. Konflikt nazwy z ręcznym wpisem zatrzymuje operację przed zapisem.

## Historia operacji i błędy

`Narzędzia → Historia operacji` (⌘Y) w pasku menu pokazuje 100 ostatnich sukcesów i błędów, także z poprzednich uruchomień. Komunikat może zniknąć z dolnej części okna, ale pozostaje w historii; przycisk przy wpisie kopiuje go razem z datą, a `Kopiuj wszystko` całą listę — do zgłoszenia problemu albo notatki.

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

W folderze projektu zostają wyłącznie manifesty własności: `.skillbox/mcp-manifest.json`, `.skillbox/docs-manifest.json` i `.skillbox.json` w każdym katalogu skilli oraz skróty wpisów MCP w `.skillbox/mcp-digests.json`. To małe pliki JSON odpowiadające na pytania „które wpisy tutaj są moje” i „czy ktoś je zmienił” — bez nich Agentbox nadpisałby ręcznie dodane skille i serwery.

Wersje do 0.7.0 zostawiały historię kopii w `<projekt>/.skillbox/sync-backups/` i `mcp-backups/`. Przy najbliższej synchronizacji te katalogi są usuwane z repozytorium.

Projekt, w którym nic się nie zmieniło, jest pomijany — nic nie jest zapisywane, a wynik to `Bez zmian`.

Ta część `Ustawienia → Backup i odzyskiwanie` dotyczy wyłącznie biblioteki: snapshotów metadanych i pełnego backupu lokalnego.

### Kosz

Usunięty skill nie znika od razu: jego folder razem z wpisem w katalogu (nazwa, tagi, źródło) trafia do `<biblioteka>/.agentbox-trash/` na 7 dni. `Ustawienia → Backup i odzyskiwanie → Kosz` pokazuje usunięte skille z przyciskiem `Przywróć`; przywrócony skill wraca bez przypisań do projektów, bo te usunięto świadomie. `Opróżnij kosz…` usuwa wszystko na zawsze, po potwierdzeniu. Po 7 dniach skill znika sam. Skilla nie da się przywrócić, gdy biblioteka ma już skill o tej nazwie — najpierw usuń albo zmień nazwę obecnego. W terminalu: `agentbox trash list`, `trash restore <skill>`, `trash empty --yes`.

### Kopie plików MCP

Zanim synchronizacja zmieni plik MCP klienta w projekcie (`.mcp.json`, `.codex/config.toml`, `opencode.json`, `.vibe/config.toml`) albo plik z hookami (`.claude/settings.local.json`, `.codex/hooks.json`, `~/.claude/settings.json`, `~/.codex/hooks.json`), jego poprzednia wersja trafia do `<biblioteka>/backups/mcp/` — poza projektem, z uprawnieniami 0600, po 20 kopii na plik. `Ustawienia → Backup i odzyskiwanie → Kopie plików MCP w projektach` (CLI: `agentbox mcp backups [projekt]`) je wypisuje, a `Przywróć…` (`agentbox mcp restore <id>`) przywraca wybraną (bieżąca wersja też dostaje kopię). Przywrócone wpisy różnią się od tego, co Agentbox zapisał ostatnio, więc kolejna synchronizacja zatrzyma się na nich jako na zmianach w projekcie; `sync project <projekt> --overwrite` zapisze znów wersję z biblioteki.

### Pełny backup lokalny

Sekcja `Automatyzacja` pokazuje ostatnią udaną pełną kopię. Błąd automatycznego backupu pozostaje widoczny w tej sekcji i historii operacji z bieżącej sesji; nie wyświetla toastu ani okna. Kolejny udany automatyczny backup usuwa ostrzeżenie z sekcji, ale zachowuje wpis błędu w historii. Przy częstym przełączaniu okien kontrola jest ograniczona do jednej próby na pięć minut.

Pełny backup lokalny chroni projekty i wszystkie wartości MCP. Powstaje automatycznie raz dziennie, gdy automatyzacja w `Ustawienia → Backup i odzyskiwanie → Automatyzacja` jest włączona; przycisk `Utwórz pełny backup` robi to samo na żądanie. Wpisana obok nazwa (np. `przed porządkami`) ułatwia znalezienie kopii zrobionej przed ryzykowną zmianą. Tworzy czytelną kopię w `<biblioteka>/backups/full/<data>/`. Zawiera `catalog.json`, `selections.json`, `projects.local.json`, `mcp.json`, `docs.json`, metadane `backup.json` oraz cały katalog `skills/`. Hasła i tokeny są widoczne lokalnie w `mcp.json`.

Folder `backups/` jest lokalny i nie jest wysyłany przez Agentbox do Gita. Pełny backup nie jest szyfrowany — nie umieszczaj go w chmurze ani repozytorium bez dodatkowego szyfrowania. Zachowywanych jest 14 ostatnich kopii bez nazwy oraz najnowsza z każdego z ostatnich 7 dni; nazwane liczą się osobno, tak samo 14, więc codzienne automatyczne ich nie wypychają. Starsze są usuwane automatycznie, więc miejsce na dysku nie rośnie bez końca. Przed przywróceniem Agentbox waliduje wszystkie pliki JSON i katalog skilli, następnie zapisuje aktualny stan w `backups/restore-rollbacks/`. Nieudana operacja automatycznie odtwarza poprzednie dane. Z interfejsu można również usunąć wybraną pełną kopię po potwierdzeniu. Kopia, której `backup.json` nie da się odczytać, nie znika z listy: jest oznaczona jako uszkodzona, z powodem, bez przycisku `Przywróć`, i można ją usunąć. Taka kopia nie liczy się jako ostatni backup, więc automatyzacja utworzy nową. W terminalu: `agentbox backup list`, `create [--name nazwa]`, `restore <nazwa> --yes` i `delete <nazwa>`.

### Eksport i import

`Ustawienia → Backup i odzyskiwanie → Eksport i import` przenosi część biblioteki na inny komputer, bez kopiowania całego folderu.

1. `Eksportuj…` pokazuje skille, serwery MCP, dokumenty, pluginy Claude i hooki. Zaznacz to, co chcesz przenieść, i kliknij `Zapisz…`. Powstaje jeden plik `.zip`.
2. Na drugim komputerze kliknij `Importuj…` i wybierz plik. Arkusz pokazuje jego zawartość. Elementy, które biblioteka już ma, są oznaczone `już jest` i domyślnie pomijane; zaznaczenie takiego elementu zastępuje obecny wersją z pliku (`zastąpi obecny`).
3. Przypisz zaimportowane elementy do projektów albo do Tego Maca i zsynchronizuj.

Plik przenosi rekordy w całości: tagi, źródła Git skilli (aktualizacje dalej działają), stan włączenia serwera MCP i wartości MCP. Skill lokalny po imporcie wskazuje na kopię w nowej bibliotece, tak jak skill napisany w aplikacji. Zastąpiony serwer, skill, plugin albo hook zachowuje swoją tożsamość, więc projekty, które go używają, dalej go używają. Projektów, ich wyborów ani backupów plik nie zawiera — to opis konkretnego komputera.

Plik zawiera wartości MCP, także tokeny, zwykłym tekstem i ma uprawnienia 0600. Przenieś go bezpośrednio (AirDrop, pendrive), nie przez chmurę ani czat, i usuń po imporcie. Import sprawdza cały plik przed zapisem: niepoprawny identyfikator, brak folderu skilla albo niedozwolone źródło Git odrzucają cały import. Zapis jest jedną operacją ze snapshotem — nieudany import zostawia bibliotekę bez zmian.

W terminalu: `agentbox export <plik.zip> --all` albo z wyborem `--skills`, `--servers`, `--docs`, `--plugins`, `--hooks`; `agentbox import <plik.zip> [--replace] [--dry-run]`.

## Analiza użycia i audyt skilli

`agentbox analyze [projekt] [--days 30]` pokazuje dla każdego projektu i dla Tego Maca, ile tokenów zajmują opisy przypisanych skilli w każdej sesji i ile razy każdy skill był użyty. Użycie pochodzi z logów Claude Code (`~/.claude/projects`): wywołania skilla przez agenta i polecenia `/skill` wpisane ręcznie, z sesji uruchomionych w folderze projektu. Liczą się też odczyty `…/<skill>/SKILL.md` z logów Codexa (`~/.codex/sessions`) — Codex nie ma narzędzia do skilli, więc przeczytanie pliku jest użyciem. Logi OpenCode i Vibe nie są czytane. Na końcu jest lista skilli z biblioteki, których nikt nie użył — kandydaci do odpięcia albo usunięcia. Te same liczby są w kolumnie `Użycie 30 dni` w `Biblioteka → Skille`.

Przy każdym miejscu `analyze` podaje też, ile znaków zajmuje lista skilli, którą Claude Code pokazuje modelowi w sesji (skille Tego Maca i projektu: nazwa i opis, każdy opis do 1536 znaków), wobec jego budżetu — `skillListingBudgetFraction` z `~/.claude/settings.json`, domyślnie 1% okna kontekstu (8000 znaków przy oknie 200K). Ponad budżetem Claude Code zostawia najrzadziej używanym skillom same nazwy, więc model rzadziej sięga po nie sam; `analyze` to zaznacza.

`agentbox lint [skill…]` sprawdza, czy skill jest dobrze napisany: czy ma `name` i `description`, czy opis nie jest za krótki, za długi albo ucinany przez Claude Code, czy mówi, kiedy użyć skilla („Use when…”, „Użyj, gdy…”), czy treść nie jest za długa i czy w folderze nie ma ukrytych plików. Te same uwagi są w kolumnie `Stan` i w szczegółach skilla.

`agentbox audit [skill…]` szuka w plikach skilli groźnych wzorców: pobierania i uruchamiania skryptu z sieci (`curl … | sh`), dekodowania i uruchamiania ukrytego kodu, czytania kluczy SSH i haseł, poleceń nadpisujących instrukcje agenta, ukrytych znaków Unicode, `sudo`. Dodanie skilli z Git robi audyt samo i dopisuje ostrzeżenie do komunikatu; aktualizacja sprawdza nową wersję w podglądzie, zanim ją przyjmiesz. Znalezisko to sygnał do przejrzenia, nie wyrok: skill o bezpieczeństwie może cytować te same polecenia.

### Porządki w konfiguracji klientów

`agentbox doctor` pokazuje śmieci w konfiguracji Claude Code, Codexa i OpenCode: projekty, których folderu już nie ma, pluginy zainstalowane dla nieistniejących folderów, nieużywane marketplace'y, dane usuniętych pluginów i stare kopie plików (`*.bak`, `*.ccr-*`). Sam raport niczego nie zmienia. `agentbox doctor --fix` usuwa przez Claude Code projekty bez folderu (`claude purge` — także ich transkrypcje, nieodwracalnie) i nieużywane marketplace'y; resztę usuwasz ręcznie. Szczegóły w [instrukcji CLI](CLI.md#porządki-w-konfiguracji-klientów).

## Git biblioteki

Skille i dokumenty mogą jechać za tobą na inny komputer przez Git. `agentbox git init <adres repozytorium>` zamienia folder biblioteki w repozytorium z `.gitignore`, który wpuszcza wyłącznie `skills/`, `catalog.json` i `docs.json`. Projekty i ich wybory opisują ten Mac, a `mcp.json` zawiera tokeny — zostają poza repozytorium, razem z backupami, snapshotami i koszem. `agentbox git push [--message tekst]` zapisuje zmiany i wypycha je; `agentbox git pull` pobiera je na drugim komputerze (odmawia, gdy biblioteka ma niezapisane zmiany, robi snapshot i cofa się, jeśli pobrana biblioteka jest nieczytelna). Pliki w projektach zmienia dopiero synchronizacja. `agentbox git status` mówi, co czeka na wysłanie. To samo jest w `Ustawienia → Ogólne → Git biblioteki`: `Włącz Git` z adresem, `Zapisz i wypchnij` z opcjonalnym opisem i `Pobierz…`. Repozytorium powinno być prywatne: skille mogą zawierać twoje notatki.

## Zarządzanie z rozmowy

`agentbox builtin-skill` dodaje do biblioteki skill `agentbox`, który uczy agenta obsługi tego CLI — wtedy wystarczy napisać „dodaj context7 do projektu X” albo „których skilli nie używam”. Przypisz go tam, gdzie chcesz z niego korzystać (np. do Tego Maca). Polecenie odświeża skill po aktualizacji Agentboxa; skilla o tej nazwie, którego nie dodał Agentbox, nie nadpisze bez `--replace`. Polecenia, które coś wypisują, przyjmują `--json` — skill korzysta z tego, żeby nie parsować tekstu.

## Pliki projektu i Git

Agentbox dopisuje generowane konfiguracje MCP oraz `.skillbox/` do lokalnego `.git/info/exclude`. Dotyczy to także projektu położonego głębiej w większym repozytorium (np. `packages/app` w monorepo) — wpisy wskazują wtedy dokładnie folder projektu. Wykluczenia są sprawdzane przy każdej synchronizacji, również gdy pliki są już aktualne, więc repozytorium zainicjalizowane po pierwszej synchronizacji dostaje ochronę przy następnej. Nie usuwa to pliku, który został wcześniej dodany do indeksu Git — dlatego, gdy przypisany serwer ma wartości lokalne (np. token), a docelowy plik (`.mcp.json`, `.codex/config.toml`, `opencode.json(c)`, `.vibe/config.toml`) jest już śledzony przez Git, synchronizacja projektu zatrzymuje się z komunikatem zamiast zapisać sekret do repozytorium. Zamień wartość na `${ZMIENNA}` albo usuń plik z indeksu (`git rm --cached <plik>`). Wygenerowane pliki MCP są zapisywane z uprawnieniami `0600` (tylko właściciel). Po pierwszej synchronizacji sprawdź:

```bash
git status
git ls-files .mcp.json .codex/config.toml opencode.json opencode.jsonc .vibe/config.toml
```

Jeżeli któreś z tych poleceń pokaże plik zawierający sekret, usuń go z indeksu i sprawdź historię repozytorium.
