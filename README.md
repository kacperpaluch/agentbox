# Agentbox

Agentbox to natywna aplikacja macOS i CLI do zarządzania skillami oraz serwerami MCP dla Claude Code, Codex, OpenCode i Mistral Vibe. Definicje są przechowywane w jednej bibliotece, a wybrane zestawy synchronizowane do folderów konkretnych projektów.

Agentbox nie uruchamia serwerów MCP i nie zastępuje klientów AI — przygotowuje dla nich pliki konfiguracyjne i katalogi skilli.

W zakładce skilli grupowanie `Repozytorium` nazywa grupę jak GitHub — `właściciel/repo`, np. `anthropics/skills` albo `ChromeDevTools/chrome-devtools-mcp` — więc dwa repozytoria o tej samej nazwie się nie zlewają. Można zaznaczyć cały nagłówek grupy (repozytorium, tag lub źródło), a następnie zbiorczo dodać tagi albo usunąć zaznaczone skille. Usunięcie zawsze wymaga potwierdzenia i odłącza skille od projektów; katalogi projektów zmienią się dopiero przy kolejnej synchronizacji.

Menu `⋯` w inspektorze projektu → `Zainstaluj plugin Claude ręcznie…` przekazuje instalację marketplace’ów i pluginów do CLI Claude Code dla wskazanego projektu. Wybierz zakres `Projekt`, aby współdzielić wpis w `.claude/settings.json`, albo `Tylko ten Mac` dla `.claude/settings.local.json`. Przed instalacją Agentbox ostrzega, że plugin może zawierać hooki, MCP i programy wykonywalne.

Pluginy można też definiować raz w `Biblioteka → Pluginy` (albo `agentbox plugin add|set|list|assign|remove`; to, co Claude Code ma faktycznie w projekcie, obsługuje `agentbox plugin installed|install|uninstall`), wybrać dla projektów i instalować podczas zwykłej synchronizacji projektu. Definicje da się poprawiać i usuwać, a projekt z zaznaczonym, jeszcze niezainstalowanym pluginem jest oznaczony jako wymagający synchronizacji.

Szczegółowy opis pierwszego uruchomienia, klasyfikacji sekretów, bezpiecznej synchronizacji i odzyskiwania danych znajduje się w [instrukcji użytkownika](docs/USER_GUIDE.md). Wszystkie polecenia terminalowe opisuje [instrukcja CLI](docs/CLI.md). Historia wydań i zmian jest prowadzona w [changelogu](CHANGELOG.md).

## Jak to wygląda

Pasek boczny ma trzy pozycje: rzeczy, które zbierasz (`Biblioteka`), miejsca, w które trafiają (`Projekty`) oraz `Ustawienia`. Backup i odzyskiwanie są w `Ustawienia → Backup i odzyskiwanie`.

Interfejs jest aktywnie rozwijany, dlatego dokumentacja opisuje przepływy i funkcje zamiast utrwalać wygląd zrzutami ekranu.

## Wymagania i uruchomienie

- macOS 14 lub nowszy,
- Xcode i Swift 6,
- Git do importowania i aktualizowania skilli.

```bash
swift run AgentboxApp       # interfejs macOS
swift run agentbox --help   # CLI
swift test                  # testy
```

Gotowy bundle aplikacji można zbudować poleceniem:

```bash
./scripts/build-app.sh
open dist/Agentbox.app

# aplikacja w obrazie instalacyjnym DMG
./scripts/build-dmg.sh
```

Publikację gotowego DMG można wykonać przez `./scripts/publish-release.sh <wersja> <plik-notatek>`. Skrypt tworzy GitHub Release, potwierdza upload artefaktu i dopiero wtedy usuwa lokalne `Agentbox.app` oraz `Agentbox-*.dmg` z `dist/`.

Skrypty wykonują build release GUI i CLI, umieszczają oba pliki wykonywalne w `dist/Agentbox.app`, tworzą wersjonowany obraz `dist/Agentbox-<wersja>.dmg` i podpisują aplikację lokalnym podpisem ad-hoc. W DMG znajduje się także skrót do `Applications`. Po przeniesieniu aplikacji do `Aplikacje` polecenie terminalowe można włączyć przez `Ustawienia → Wiersz poleceń (CLI) → Zainstaluj CLI`. Symlink wskazuje binarkę wewnątrz aplikacji, więc aktualizacje Agentbox obejmują też CLI. Taki bundle działa na bieżącym Macu, ale nie jest jeszcze podpisany certyfikatem Apple Developer ani notarized do publicznej dystrybucji, dlatego macOS może przy pierwszym uruchomieniu wymagać użycia `Otwórz` z menu kontekstowego.

Od wersji 0.3.0 Agentbox sprawdza raz dziennie podpisany kanał aktualizacji Sparkle. Zachowanie można zmienić w `Ustawienia → Aktualizacje`, a ręczne sprawdzenie uruchomić z menu aplikacji. Wersję 0.3.0 trzeba jeszcze zainstalować ręcznie; kolejne wydania będą już dostępne z poziomu aplikacji. Brak Developer ID oznacza, że przy pierwszym uruchomieniu nowo zainstalowanej wersji macOS może nadal wyświetlić ostrzeżenie Gatekeepera.

## Folder biblioteki

Domyślna lokalizacja to `~/Library/Application Support/Skillbox`. Stara nazwa została zachowana, aby aktualizacja aplikacji nie odcięła wcześniej utworzonych danych. W `Ustawienia → Folder biblioteki` można podłączyć istniejącą bibliotekę bez kopiowania albo wskazać pusty katalog, do którego zostaną skopiowane aktualne dane. Gdy bieżąca biblioteka jest niedostępna, nie ma czego kopiować — wtedy wskaż folder istniejącej biblioteki. Nieudane kopiowanie usuwa to, co zdążyło trafić do wybranego folderu.

```text
Skillbox/
├── catalog.json           # katalog skilli, źródła i tagi
├── selections.json        # co jest przypięte do którego miejsca
├── projects.local.json    # projekty i lokalne ścieżki
├── mcp.json               # definicje serwerów MCP
├── docs.json              # definicje dokumentów
└── skills/
    └── nazwa-skilla/SKILL.md
```

`selections.json` odpowiada na jedno pytanie: co trafia w które miejsce. Jeden klucz na miejsce — id projektu, id folderu nadrzędnego albo `global` — a pod nim narzędzia, skille, tagi skilli, wykluczenia, serwery MCP, tagi MCP, dokument i tagi dokumentów. Pozostałe pliki trzymają już wyłącznie definicje: `catalog.json` skille, `mcp.json` serwery, `docs.json` dokumenty.

Wszystkie wartości MCP — także hasła i tokeny — są przechowywane jawnie, lokalnie w `mcp.json`. Chroń folder biblioteki jak plik z hasłami.

Dla CLI można wskazać inną bibliotekę:

```bash
SKILLBOX_HOME="$HOME/Documents/AgentboxData" swift run agentbox list
```

## Skille

### Dodawanie

`Napisz własny` otwiera edytor, w którym można napisać albo wkleić skill bez zakładania katalogu na dysku — Agentbox dopisuje nagłówek YAML z nazwą i opisem, a wklejony plik z własnym blokiem `---` zapisuje bez zmian. Taki skill jest lokalny, więc później można go edytować w aplikacji. `Z dysku` przyjmuje katalog zawierający `SKILL.md` i kopiuje cały skill do biblioteki. `Z Git` przyjmuje URL oraz opcjonalny podfolder. Jeśli znalezionych zostanie wiele katalogów z `SKILL.md`, każdy jest importowany osobno. Można też wkleić kilka URL-i — po jednym w linii.

Linki GitHub wskazujące konkretny katalog są rozpoznawane automatycznie. Przykład `https://github.com/anthropics/skills/tree/main/skills/docx` zostanie rozłożony na repozytorium `anthropics/skills`, branch `main` i podfolder `skills/docx`.

```bash
swift run agentbox new moje-notatki --name "Moje notatki" --description "Zasady pisania" --file ./notatki.md
swift run agentbox add ./my-skill
swift run agentbox add https://github.com/user/repo.git --path skills
swift run agentbox add https://github.com/user/repo.git --path skills/seo --branch main
swift run agentbox adopt-library --yes
```

Skill zapisany bezpośrednio w folderze `skills/` biblioteki (np. przez asystenta AI albo w edytorze) nie ma jeszcze wpisu w katalogu. Agentbox wykrywa taki folder i pokazuje go na banerze nad listą skilli z przyciskiem `Dodaj do biblioteki`; w CLI listuje go `agentbox adopt-library`, a dodaje `agentbox adopt-library --yes`. Folder musi mieć `SKILL.md`, nazwę złożoną z małych liter, cyfr i myślników, a pole `name` w nagłówku — jeśli jest — musi się z nią zgadzać. Folder, który tych warunków nie spełnia, zostaje na banerze z opisem problemu.

### Edycja i przejmowanie

Skille dodane z dysku można edytować w aplikacji przyciskiem `Edytuj SKILL.md`; zapis oznacza projekty z tym skillem jako nieaktualne. Skille z Git są tylko do odczytu, bo `Aktualizuj` zastąpiłoby zmiany zawartością repozytorium.

Skill może mieć skrypty i inne pliki obok `SKILL.md`. Przy tworzeniu skilla w aplikacji dodaje je `Dodaj skrypty i pliki…`, później — `Dodaj pliki…` w szczegółach skilla albo `agentbox attach <skill> <plik|folder...>`. Szczegóły skilla pokazują listę takich plików; synchronizacja kopiuje je do projektów razem z uprawnieniami.

Skill poprawiony wprost w folderze projektu — tam, gdzie pracujesz — można oddać z powrotem do biblioteki przez `⋯ → Przejmij z projektu…` albo `agentbox project adopt-changes <nazwa> --yes`. Wersja z projektu zastępuje kopię biblioteczną, a pozostałe projekty dostają ją przy swojej synchronizacji. Dwa projekty, które zmieniły ten sam skill inaczej, zatrzymują operację, zamiast po cichu wybierać jedną wersję. To samo dotyczy kopii na Tym Macu (np. `~/.claude/skills`): podgląd w inspektorze `Ten Mac` i `agentbox sync global --dry-run` ostrzegają, że synchronizacja nadpisze taką zmianę, a `Przejmij zmiany do biblioteki…` albo `agentbox global adopt-changes --yes` przenosi ją do biblioteki.

Ręcznie napisany katalog ze `SKILL.md`, który leży w projekcie i blokuje synchronizację, można przejąć do biblioteki w tym samym oknie albo przez `agentbox project adopt <nazwa> --yes`. Po przejęciu katalog w projekcie jest identyczny z kopią biblioteczną, więc pierwsza synchronizacja przejmuje go pod zarząd Agentbox — przejęty skill można od razu przypisać i synchronizować także w projekcie, z którego pochodzi.

### Tagi, filtrowanie i aktualizacje

- tagi można edytować w szczegółach skilla,
- checkboxy pozwalają masowo dodawać tagi,
- lista obsługuje wyszukiwanie, filtrowanie po tagu i sortowanie,
- projekt może wskazywać konkretne skille albo dynamiczne tagi,
- `Sprawdź aktualizacje` pyta najpierw o głowę repozytorium i pobiera tylko te, które faktycznie się ruszyły; pobrane porównuje zawartością poszczególnych skilli, a nie rewizją całego repozytorium,
- podgląd pozwala wybrać aktualizacje i obejrzeć zmiany wszystkich plików, również skryptów, zasobów binarnych, dowiązań i uprawnień; `.git` oraz `.DS_Store` są pomijane,
- `Aktualizuj` i `Aktualizuj <liczba>` również otwierają podgląd. Dopiero `Przyjmij wybrane` zapisuje dokładnie obejrzane wersje, po utworzeniu pełnego backupu. Zmiana biblioteki od czasu podglądu zatrzymuje zapis. Projekty synchronizujesz osobno.

```bash
swift run agentbox tag my-skill seo audit
swift run agentbox update my-skill
swift run agentbox update --all
```

`update --all` sprawdza i pobiera wszystkie dostępne aktualizacje skilli Git. Nie synchronizuje automatycznie folderów projektów; po aktualizacji użyj `agentbox sync project <nazwa>` albo `Synchronizuj wszystko` w GUI.

W GUI `Narzędzia → Odśwież bibliotekę i zsynchronizuj projekty` pokazuje najpierw podgląd aktualizacji. Zatwierdzenie tworzy pełny backup **przed** zmianą skilli, przyjmuje wybrane wersje i synchronizuje projekty. Odznaczone aktualizacje można przyjąć później.

CLI `agentbox refresh` wykonuje ten workflow bez okna wyboru. `agentbox update --all --dry-run` lub `agentbox update <skill> --dry-run` wyświetla wcześniej różnice bez zapisu; osobne uruchomienie aktualizacji sprawdza źródła ponownie.

### Usuwanie

`Usuń` w szczegółach skilla usuwa jego kopię z biblioteki i bezpośrednie przypisania do projektów. Nie modyfikuje źródłowego katalogu ani repozytorium. Wcześniej zsynchronizowana kopia znika z projektu podczas kolejnej synchronizacji.

## Projekty i synchronizacja

Zaznaczony projekt otwiera się w inspektorze po prawej. `Przegląd` pokazuje, co Agentbox wybrał i dlaczego: bezpośrednio, przez tag albo z folderu nadrzędnego — z wykluczonymi skillami, wyłączonymi MCP, plikami do dodania lub usunięcia i lokalnymi zmianami skilli. `Wybór` zmienia przypisania na miejscu w zwijanych sekcjach (z jawnym `Zapisz`), pluginy zainstalowane przez Claude Code są na końcu `Przeglądu`, a przełącznik `Z folderu / Własne` decyduje, skąd projekt bierze ustawienia (`agentbox project own|follow`). W wierszu tabeli przycisk `Synchronizuj` pojawia się tylko przy projektach ze zmianami do zapisania. W terminalu: `agentbox project explain <nazwa>`.

Stan dotyczy konfiguracji Agentbox i plików, nie faktycznego załadowania narzędzi w sesji klienta AI. Globalny wybór skilli jest pokazany osobno, bez sprawdzania jego synchronizacji.

Projekt wskazuje istniejący folder na dysku oraz obsługiwane narzędzia. Można mu przypisać pojedyncze skille, serwery MCP i dokument `AGENTS.md`/`CLAUDE.md` albo wybierać każdy typ dynamicznie według tagów.

Opcja `Dodaj wiele` przyjmuje folder nadrzędny, wykrywa jego bezpośrednie podfoldery i pozwala utworzyć z nich projekty. Foldery już dodane do Agentbox są pomijane. Ustawienia zapisują się domyślnie na samym folderze nadrzędnym, a jego projekty je dziedziczą — jedna zmiana w folderze obejmuje wszystkie. Pojedynczy projekt może przejść na własne ustawienia przełącznikiem w inspektorze, a odznaczenie opcji przy dodawaniu daje każdemu projektowi niezależną kopię konfiguracji.

Projekty dodane wcześniej można objąć wspólnymi ustawieniami przez `⋯ → Wspólne ustawienia…` w nagłówku ich grupy.

Folder nadrzędny może też obserwować nowe podfoldery. Świeżo sklonowane repozytorium pojawia się wtedy jako pytanie nad listą projektów: dodać i zsynchronizować, dodać bez synchronizacji, czy pomijać. Odmowa jest zapamiętywana.

Lista projektów jest grupowana według folderu nadrzędnego, dzięki czemu projekty z jednego katalogu roboczego są widoczne razem. Każdą grupę można zwinąć osobno albo rozwinąć i zwinąć wszystkie grupy z menu pod listą.

`Synchronizuj wszystko` przy projekcie pokazuje podgląd i synchronizuje jego skille, konfiguracje MCP oraz dokument. `Synchronizuj wszystkie projekty` najpierw przygotowuje plan dla całej listy, a następnie wykonuje tę samą transakcyjną operację kolejno dla każdego projektu. Przy wielu projektach pomagają wyszukiwarka, filtr `Do synchronizacji / Problemy`, `Synchronizuj grupę` w nagłówku folderu oraz zaznaczanie kilku projektów naraz — do synchronizacji, usunięcia albo przełączenia na ustawienia folderu.

| Narzędzie | Skille w projekcie | MCP w projekcie |
|---|---|---|
| Claude Code | `.claude/skills/` | `.mcp.json` |
| Codex | `.codex/skills/` | `.codex/config.toml` |
| OpenCode | `.opencode/skills/` | istniejący `opencode.jsonc` lub nowy `opencode.json` |
| Mistral Vibe | `.vibe/skills/` | `.vibe/config.toml` |

Dokument, jeśli jest przypisany, ląduje niezależnie od listy narzędzi jako `AGENTS.md` i `CLAUDE.md` w katalogu głównym projektu — zobacz [Dokumenty](#dokumenty-agentsmd--claudemd).

Plik `.skillbox.json` w każdym katalogu skilli śledzi tylko elementy zarządzane przez Agentbox. Obce katalogi nie są usuwane.

Usunięcie projektu usuwa jedynie wpis i przypisania MCP z Agentbox. Folder projektu i wszystkie jego pliki pozostają na dysku.

### Używane narzędzia

`Ustawienia → Ogólne → Używane narzędzia` mówi, z których klientów korzystasz na tym Macu. Wyłączony klient znika z wyboru w edytorach, a każda synchronizacja — projektów i globalna — go pomija: nie zapisuje ani nie usuwa jego plików. Projekty zachowują go w swoich ustawieniach, więc po ponownym włączeniu wystarczy zsynchronizować. Żeby usunąć pliki klienta z projektu, odznacz go w ustawieniach projektu albo użyj `Usuń i posprzątaj pliki`. W CLI: `agentbox tools` i `agentbox tools set claude,codex`; `--tools` domyślnie przyjmuje włączonych klientów. `agentbox project add-tool vibe` dodaje klienta naraz do wszystkich folderów i projektów.

### Mistral Vibe

Vibe czyta skille z `.vibe/skills/` i serwery MCP z bloków `[[mcp_servers]]` w `.vibe/config.toml`, ale tylko w folderze, który oznaczysz w Vibe jako zaufany — w pozostałych pliki leżą, a Vibe ich nie widzi. Serwery z projektu dokładają się do tych z `~/.vibe/config.toml`; serwer o tej samej nazwie zastępuje globalny. Agentbox dopisuje własny blok na końcu pliku, a resztę ustawień zostawia bez zmian.

Vibe nie rozwija `${ZMIENNA}` i nie przekazuje serwerom STDIO zmiennych systemowych, więc synchronizacja zatrzymuje się, gdy serwer STDIO odwołuje się do zmiennej — zapisz wartość w serwerze albo odznacz Vibe w tym projekcie. Serwer HTTP może pobierać ze zmiennej jeden nagłówek (`api_key_env`), a transport SSE nie jest obsługiwany. Vibe nie ma też odpowiednika wyłączania serwerów globalnych w projekcie. Serwer logujący się przez OAuth dodaj w samym Vibe (`vibe mcp add <url>`), a nie przypisuj go w Agentbox do projektu z Vibe: wpis z projektu nie ma danych logowania, a zastąpiłby globalny wpis o tej samej nazwie.

## MCP

### Serwery i tagi

Obsługiwane są lokalne serwery STDIO i zdalne HTTP oraz SSE, argumenty, zmienne środowiskowe, nagłówki, wartości lokalne oraz odwołania do zmiennych systemowych. Każdy serwer może mieć tagi. Projekt wybiera dowolne pojedyncze serwery albo wszystkie serwery oznaczone wskazanym tagiem; serwery `n8n` i `n8n-tailscale` mogą działać równocześnie.

Usunięcie serwera usuwa jego bezpośrednie przypisania i kasuje jego wartości z lokalnego pliku sekretów. Wynikowe pliki projektów są aktualizowane podczas kolejnej synchronizacji.

Checkboxy przy serwerach pozwalają zaznaczyć kilka naraz i dodać im tagi jedną operacją — `Dodaj tagi (N)` w pasku akcji, tak samo jak w Bibliotece.

Menu serwera zawiera też `Duplikuj…`. Wpisz własną nową nazwę techniczną, a Agentbox utworzy niezależną kopię 1:1 całej konfiguracji — także URL-a, argumentów, zmiennych, nagłówków, wartości lokalnych i tagów. Kopia nie przejmuje przypisań do projektów — wybierasz ją świadomie tam, gdzie ma działać.

### Import JSON

`Dodaj serwer → JSON` obsługuje cały obiekt z `mcpServers`, samą mapę serwerów, a także pojedynczą definicję serwera (`command`/`args`/`env` albo `url`). Przy pojedynczym obiekcie Agentbox proponuje nazwę z argumentów; można ją wpisać samodzielnie przed analizą. Można zaznaczyć tylko wybrane serwery do importu, a po imporcie przypisać im tagi. Jeśli macOS zamieni cudzysłowy JSON-a na typograficzne, importer rozpozna je automatycznie.

Zakładka `Dodaj serwer → AI` przyjmuje instrukcję instalacji lub fragment README i prosi OpenAI o sam JSON MCP. Klucz API zapisuje się w pęku kluczy macOS, a nazwa modelu w ustawieniach aplikacji, więc kolejne dodanie zaczyna się od gotowego formularza. Klucz nigdy nie trafia do biblioteki ani do kopii zapasowych; przycisk `Usuń zapamiętany klucz` usuwa go z pęku kluczy. AI nie importuje ani nie synchronizuje niczego samodzielnie: wygenerowany JSON zawsze przechodzi przez podgląd i wybór serwerów.

Wartość zapisana jako `${NAZWA_ZMIENNEJ}` odwołuje się do zmiennej systemowej; każda pozostała wartość jest zapisywana wprost lokalnie w `mcp.json`.

### Edycja jako JSON

`Biblioteka → MCP` → dwuklik na serwerze → `JSON` pokazuje `command`/`args`/`url`/`env`/`headers` jednego serwera jako zwykły tekst do ręcznej edycji. Wartości pozostają lokalne; `${NAZWA_ZMIENNEJ}` oznacza odczyt ze środowiska systemowego. Ten tryb zastępuje sekcję `Zmienne i nagłówki`, zamiast pokazywać ją obok.

Przycisk `Edytuj całą konfigurację` na liście serwerów otwiera osobny, prosty widok dla całej konfiguracji naraz, wypełniony aktualnym stanem: popraw i `Zapisz` — bez kroku analizy i zaznaczania serwerów, bo to edycja własnej konfiguracji, a nie import z zewnątrz. Poprawki nadpisują serwery o tej samej nazwie, reszta zostaje bez zmian. Ta ceremonia (analiza, wybór serwerów, klasyfikacja pól) zostaje tam, gdzie faktycznie jest potrzebna — w `Dodaj serwer → JSON` lub `AI`.

### Bezpieczne scalanie

Agentbox zachowuje niezależne, ręczne ustawienia w plikach projektu. Konflikt nazwy z ręcznym wpisem zatrzymuje synchronizację zamiast nadpisywać dane.

```text
.skillbox/mcp-manifest.json     # wpisy zarządzane przez Agentbox
                                # kopie sprzed zapisu są tymczasowe;
                                # repozytorium dostaje tylko manifest
```

Kopia sprzed zapisu powstaje w katalogu tymczasowym i znika po zakończeniu operacji. Agentbox nie zostawia historii kopii w folderach projektów — repozytorium dostaje wyłącznie manifesty własności. Jeśli źródłem jest `opencode.jsonc`, podgląd ostrzega, że komentarze i formatowanie zostaną utracone podczas przepisania pliku.

GUI pokazuje również pełny plan zmian skilli dla każdego narzędzia. Synchronizacja skilli i MCP działa jako jedna transakcja: błąd na dowolnym etapie przywraca zarządzane katalogi i pliki do stanu sprzed operacji. Kopia użyta do cofnięcia jest tymczasowa i znika po operacji. Projekt bez faktycznych zmian jest pomijany: nic nie jest zapisywane. To samo dotyczy CLI — `agentbox sync project` i `agentbox sync all` używają tej samej ścieżki transakcyjnej.

Podgląd synchronizacji pokazuje różnicę linia po linii między tym, co leży w pliku projektu, a tym, co zostanie zapisane — nie tylko liczbę zmian. Każdy skill w bibliotece mówi, do ilu projektów trafia (`agentbox usage <skill>`), a potwierdzenia usunięcia powtarzają tę liczbę, zanim cokolwiek zniknie. Agentbox obserwuje folder biblioteki i odświeża okno, gdy ktoś zmieni ją poza aplikacją — z terminala, w edytorze albo przywracając backup. `Sprawdź stan` sprawdza wszystkie projekty naraz i oznacza każdy z nich: aktualny, liczba zmian do synchronizacji, zablokowany albo brak folderu. Liczy się także zmiana samej treści — poprawiony serwer MCP, przepisany dokument czy skill zmieniony w folderze biblioteki — nie tylko dodanie lub usunięcie pozycji. To samo w terminalu daje `agentbox project status`.

Agentbox zastępuje wyłącznie katalogi skilli wymienione w swoim manifeście `.skillbox.json`. Katalog o tej samej nazwie, który nie pochodzi z Agentbox, zatrzymuje synchronizację zamiast zostać nadpisany — tak samo jak ręcznie dodany serwer MCP. Jedyny wyjątek to katalog identyczny bajt w bajt z kopią biblioteczną, czyli skill świeżo przejęty z projektu: nadpisanie identycznej zawartości niczego nie niszczy, więc synchronizacja przejmuje go zamiast się zatrzymać.

Pliki konfiguracyjne i manifesty powstają tylko wtedy, gdy projekt ma co synchronizować. Projekt bez wybranych skilli i serwerów MCP pozostaje nietknięty, a puste szkielety (`.mcp.json` z pustym `mcpServers`, `config.toml` z samymi znacznikami) pozostawione przez starsze wersje znikają przy najbliższej synchronizacji. Odznaczenie narzędzia w projekcie również sprząta jego pliki przy kolejnej synchronizacji, zamiast zostawiać je osierocone.

`Synchronizuj wszystkie projekty` liczy plan dla wszystkich projektów przed pierwszym zapisem, a po zakończeniu pokazuje wynik dla każdego projektu osobno: zsynchronizowany, cofnięty po błędzie albo pominięty. W trakcie okno pokazuje pasek postępu z licznikiem `3/30` i nazwą projektu, którym akurat się zajmuje — najpierw dla fazy sprawdzania planu, potem dla zapisu. `Sprawdź stan` liczy się tak samo, licznikiem obok listy projektów.

### Skille globalne

Wiersz `Ten Mac` na górze tabeli `Projekty` synchronizuje wybrane skille do katalogów użytkownika zamiast do projektu: `~/.claude/skills`, `~/.codex/skills`, `~/.config/opencode/skills` i `~/.vibe/skills`. Może też nieść jeden dokument z biblioteki — globalne instrukcje, które trafiają w całości do `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, `~/.config/opencode/AGENTS.md` i `~/.vibe/AGENTS.md`. Wybór narzędzi, skilli, tagów i dokumentu jest zapisywany, a podgląd pokazuje zmiany przed zapisem. Globalnie nie trafiają serwery MCP — pliki, w których żyłby globalny serwer MCP, to pliki, których Agentbox celowo nigdy nie zapisuje.

### Domyślne dla nowych projektów

`Ustawienia → Domyślne dla nowych projektów → Edytuj…` zapisuje lokalny szablon skilli, serwerów MCP i dokumentów. `Dodaj projekt` oraz `Dodaj wiele` zaczynają od niego (albo od pustego wyboru — przełącznik `Zacznij od`) i można go zmienić przed zapisem. Zmiana domyślnych nie wpływa na istniejące projekty.

```bash
swift run agentbox sync global --skills seo-audit,docx --tags seo --tools claude,opencode
swift run agentbox sync all
```

W `Ustawienia → Backup i odzyskiwanie → Automatyzacja` widać ostatnią udaną pełną kopię oraz błąd automatycznego backupu, jeśli wystąpił. Sukces i błąd trafiają do historii operacji z bieżącej sesji; błąd automatyzacji nie przerywa pracy toastem ani oknem.

`Ustawienia → Backup i odzyskiwanie` pozwala przywrócić snapshot metadanych biblioteki albo pełny backup lokalny. Pliki w folderach projektów odtwarza się ponowną synchronizacją, a czyści przez `Usuń i posprzątaj pliki`. Przed przywróceniem Agentbox automatycznie zachowuje aktualny stan.

Stare przypisania MCP i dokumentów są utrwalane także podczas edycji ich definicji; świadomie wyczyszczone przypisania nie wracają po ponownym otwarciu biblioteki. Przywracanie snapshotu zachowuje ochronę `mcp.json` (0600), również gdy plik trzeba odtworzyć od zera. Jeśli cofnięcie zapisu metadanych lub ustawień pluginów zawiedzie, komunikat podaje oba błędy i ścieżkę zachowanej lokalnej kopii ratunkowej.

### Wartości MCP

Wartości MCP są zapisywane lokalnie wprost w `mcp.json`, a pełny backup lokalny obejmuje ten plik. Podczas synchronizacji wartości mogą zostać zapisane jawnie w plikach projektu.

Jeśli projekt jest repozytorium Git albo leży wewnątrz repozytorium (np. pakiet w monorepo), Agentbox dopisuje do lokalnego `.git/info/exclude` poniższe wpisy — w drugim przypadku poprzedzone ścieżką projektu względem korzenia repozytorium:

```text
.mcp.json
.codex/config.toml
opencode.json
opencode.jsonc
.vibe/config.toml
```

Nie usuwa to pliku, który został już wcześniej dodany do Git. Dlatego, gdy serwer ma wartości lokalne (np. token), a docelowy plik jest już śledzony przez Git, synchronizacja zatrzymuje się zamiast zapisać sekret do repozytorium — zamień wartość na `${ZMIENNA}` albo usuń plik z indeksu (`git rm --cached`). Wygenerowane pliki MCP mają uprawnienia `0600`. Zawsze warto sprawdzić `git status` oraz historię repozytorium.

### OAuth

Serwery logujące się przez OAuth zapisuje się tylko jako URL. Logowanie przez przeglądarkę wykonuje Claude, Codex albo OpenCode. Vibe potrzebuje w konfiguracji serwera osobnego bloku OAuth, którego Agentbox nie zapisuje — taki serwer dodaj w Vibe poleceniem `vibe mcp add <url>` (zobacz [Mistral Vibe](#mistral-vibe)). Token OAuth znajduje się w magazynie danego klienta, nie w Agentbox, i nie jest nadpisywany podczas synchronizacji. Każde narzędzie uwierzytelnia się osobno.

### Serwery klientów (Codex i Claude Code)

Codex CLI, jego wtyczka IDE i aplikacja ChatGPT Desktop dzielą jeden plik `~/.codex/config.toml` — serwer dodany w którymkolwiek z nich ładuje się automatycznie w każdym projekcie Codexa. Claude Code ma analogiczny mechanizm: serwer dodany w zasięgu `user` (`~/.claude.json`) też trafia wszędzie. Agentbox nie zarządza tymi plikami, tylko je odczytuje i pozwala wyłączyć wybrany serwer dla jednego projektu. W aplikacji otwiera to `Projekty → Ten Mac → Serwery klientów…` (`agentbox mcp global list/disable/enable <projekt>` — patrz [instrukcja CLI](docs/CLI.md#globalne-serwery-codex-i-claude-code)). Dla Codexa Agentbox dopisuje samo `enabled = false` bez powtarzania `command`/`args`; dla Claude Code nazwa trafia do `disabledMcpServers` w `.claude/settings.local.json`, obok pozostałych ustawień w tym pliku.

### CLI MCP

```bash
swift run agentbox mcp server add context7 --command npx --args "-y,@upstash/context7-mcp"
swift run agentbox mcp server add docsearch --url https://mcp.example.com/mcp
swift run agentbox mcp assign website --servers context7,docsearch --tags seo
swift run agentbox mcp preview website
swift run agentbox mcp sync website
```

`agentbox sync project` synchronizuje razem skille, MCP, dokumenty i pluginy, tak jak `Synchronizuj` w GUI; `agentbox mcp sync` zapisuje wyłącznie pliki MCP. Serwery można też importować i eksportować jako JSON (`agentbox mcp import`, `agentbox mcp export`).

## Dokumenty (AGENTS.md / CLAUDE.md)

Zakładka `Dokumenty` w `Bibliotece` zbiera współdzielone teksty, przypisywane do projektów wprost albo przez tag — dokładnie tak samo jak skille i serwery MCP. Każdy dokument ma swój tekst, zapisywany raz.

Zsynchronizowany dokument trafia zawsze jako **para plików w katalogu głównym projektu**: `AGENTS.md` z pełną treścią i `CLAUDE.md` wygenerowany automatycznie jako jedna linijka — `@AGENTS.md`. To udokumentowany mechanizm importu plików w Claude Code. Nowsze wersje Claude Code czytają `AGENTS.md` samodzielnie, ale tylko wtedy, gdy nie ma żadnego `CLAUDE.md` ani `CLAUDE.local.md` — import działa zawsze i nie dubluje treści, więc jeden tekst obsługuje oba narzędzia. `CLAUDE.md` nie jest edytowalny osobno.

Do jednego projektu może pasować tylko jeden dokument naraz — `AGENTS.md` ma jedną treść. Więcej niż jedno dopasowanie przez tagi zatrzymuje synchronizację jako konflikt, zamiast wybierać dowolne.

Synchronizacja nadpisuje cały plik, tak jak katalog skilla. Ręcznie napisany `AGENTS.md`, którym Agentbox jeszcze nie zarządza, blokuje zapis zamiast zostać nadpisany — ten sam mechanizm ochrony co przy nieznanym katalogu skilla czy ręcznym wpisie MCP. Wyjątkiem jest plik identyczny bajt w bajt z treścią dokumentu: zostaje przejęty bez pytania. Własny `CLAUDE.md` projektu nie blokuje synchronizacji: Agentbox dopisuje na jego końcu oznaczony blok z importem `@AGENTS.md` (znacznik jest komentarzem HTML, który Claude Code pomija przy wczytywaniu), a resztę pliku zostawia bajt w bajt. Plik, który już importuje `AGENTS.md`, zostaje bez zmian. Wyjątkiem jest `CLAUDE.md` powtarzający tylko treść przypisanego dokumentu (z dopisanym blokiem albo bez niego, bez względu na puste linie) — tak zostaje po przeniesieniu własnego `CLAUDE.md` do biblioteki. Agentbox zastępuje go wtedy samym `@AGENTS.md`, żeby Claude Code nie wczytywał tej samej treści dwa razy; tekst zostaje w dokumencie w bibliotece, a odpięcie dokumentu usuwa taki plik razem z `AGENTS.md`. Odpięcie dokumentu albo sprzątanie projektu usuwa tylko ten blok — a wygenerowany w całości `CLAUDE.md` znika razem z `AGENTS.md`.

```bash
swift run agentbox docs new standard --tags backend --file agents.md
swift run agentbox docs assign website --docs standard --tags backend
swift run agentbox docs preview website
swift run agentbox docs sync website
```

Przed zapisem danych Agentbox tworzy także lokalny snapshot `catalog.json`, `projects.local.json`, `selections.json`, `mcp.json` i `docs.json` w `.agentbox-snapshots/`. Zachowuje 10 ostatnich snapshotów oraz najnowszy z każdego z ostatnich 7 dni; folder snapshotów nie jest częścią pełnych kopii.

## Pełny backup lokalny

Powstaje automatycznie raz dziennie (dopóki włączona jest automatyzacja w `Ustawienia → Backup i odzyskiwanie → Automatyzacja`), a przycisk `Utwórz teraz` robi to samo na żądanie, np. przed ryzykowną operacją. Czytelny folder powstaje w `backups/full/` i zawiera skille, projekty, lokalne ścieżki oraz pełną konfigurację MCP. Kopia zawiera jawne hasła i tokeny, nie jest szyfrowana, dlatego należy chronić ją jak plik z hasłami. Zachowywanych jest 14 ostatnich kopii, starsze są usuwane automatycznie.

## Ograniczenia i bezpieczeństwo

- `mcp.json` może zawierać jawne hasła i tokeny oraz nie jest szyfrowany.
- Podgląd oraz wynikowe pliki MCP mogą zawierać jawne sekrety.
- Agentbox nie uruchamia ani nie testuje serwerów MCP.
- Agentbox nie przeprowadza OAuth i nie zarządza sesją klienta.
- Usunięcie projektu nigdy nie usuwa folderu projektu; sprzątanie plików obejmuje wyłącznie pozycje z manifestów Agentbox.
- Skille pochodzące z Git są w aplikacji tylko do odczytu.
- Aktualizacje Git są wykonywane wyłącznie na żądanie.

## Typowy przepływ

1. Dodaj skille z dysku lub Git.
2. Przypisz im tagi.
3. Zaimportuj serwery MCP i przypisz im tagi.
4. Dodaj projekt i wskaż jego folder.
5. Wybierz narzędzia, skille oraz serwery MCP pojedynczo lub według tagów.
6. Kliknij `Synchronizuj wszystko`.
7. Sprawdź podgląd i zatwierdź zapis.
8. Uruchom wybranego klienta w folderze projektu.
9. Dokończ OAuth w kliencie, jeśli serwer go wymaga.
10. Utwórz pełny backup lokalny biblioteki.
