# Agentbox

Agentbox to natywna aplikacja macOS i CLI do zarządzania skillami, serwerami MCP, dokumentami (`AGENTS.md`), pluginami Claude Code i hookami dla Claude Code, Codex, OpenCode i Mistral Vibe. Definicje leżą w jednej bibliotece, a wybrane zestawy są synchronizowane do folderów projektów i do katalogów użytkownika na tym Macu.

Agentbox nie uruchamia serwerów MCP, nie przeprowadza OAuth i nie zastępuje klientów AI — przygotowuje dla nich pliki konfiguracyjne i katalogi skilli. Każdą synchronizację poprzedza podgląd zmian, zapis jest transakcyjny, a ręcznie dodane skille i wpisy MCP nigdy nie są nadpisywane.

W bibliotece kliknij przypisania skilla, MCP, dokumentu, pluginu lub hooka, żeby wybrać projekty i sprawdzić zasięg zmian. Skille, dokumenty i hooki możesz też przypisać globalnie. Przykładowo `agentbox assign skill raporty --global off --add sklep` zmienia wybór w jednym zapisie. Pliki aktualizujesz później przez synchronizację.

## Dokumentacja

- [Instrukcja użytkownika](docs/USER_GUIDE.md) — okno aplikacji, synchronizacja, wartości MCP, folder biblioteki, backup, kosz, odzyskiwanie, analiza użycia, jakość (`lint`) i audyt skilli, aktualizacje scalające zmiany z biblioteki, Git biblioteki oraz eksport i import wybranych elementów na inny komputer.
- [Instrukcja CLI](docs/CLI.md) — wszystkie polecenia `agentbox`; to samo w skrócie daje `agentbox --help`. `agentbox doctor` pokazuje pozostałości w konfiguracji Claude Code, Codexa i OpenCode (projekty bez folderu, osierocone pluginy, stare kopie plików).
- [Changelog](CHANGELOG.md) — historia wydań.

## Instalacja

1. Pobierz `Agentbox-<wersja>.dmg` z [GitHub Releases](https://github.com/kacperpaluch/agentbox/releases) i przenieś aplikację do `Aplikacje`.
2. Aplikacja nie ma podpisu Developer ID ani notaryzacji, więc przy pierwszym uruchomieniu macOS może wymagać `Otwórz` z menu kontekstowego.
3. Polecenie terminalowe włączysz w `Ustawienia → Wiersz poleceń (CLI) → Zainstaluj CLI` — powstaje dowiązanie `/usr/local/bin/agentbox` do binarki w aplikacji, więc aktualizuje się razem z nią.
4. Podpowiadanie poleceń w zsh: dopisz do `~/.zshrc`, po `compinit`, linię `source <(agentbox completion zsh)`.

Kolejne wersje aplikacja pobiera sama (Sparkle, podpisany kanał aktualizacji); ustawienia są w `Ustawienia → Aktualizacje`.

## Budowanie ze źródeł

Wymagania: macOS 14 lub nowszy, Xcode ze Swift 6, Git.

```bash
swift run AgentboxApp       # okno aplikacji
swift run agentbox --help   # CLI
swift test                  # testy

./scripts/build-app.sh      # dist/Agentbox.app
./scripts/build-dmg.sh      # dist/Agentbox-<wersja>.dmg
```

`SKILLBOX_HOME=<folder>` otwiera inną bibliotekę — w CLI i w oknie — bez ruszania prawdziwej i bez zapisu historii operacji. Synchronizacja `Ten Mac`, która zapisuje do prawdziwych katalogów użytkownika, jest wtedy zablokowana. Zasady pracy z kodem i proces wydania opisuje [AGENTS.md](AGENTS.md).

## Bezpieczeństwo

- Wartości MCP, także hasła i tokeny, są zapisane jawnie w `mcp.json` w folderze biblioteki (uprawnienia 0600, bez szyfrowania). Pełne backupy i snapshoty zawierają ten plik i nie opuszczają tego Maca.
- Podgląd i wynikowe pliki MCP projektów mogą zawierać jawne wartości. Agentbox dopisuje je do `.git/info/exclude` i zatrzymuje synchronizację, gdy plik z sekretem jest już śledzony przez Git.
- Plik eksportu (`Ustawienia → Backup i odzyskiwanie → Eksport i import`, `agentbox export`) zawiera wartości MCP zwykłym tekstem; ma uprawnienia 0600 — przenieś go bezpośrednio i usuń po imporcie.
- Usunięcie projektu nigdy nie usuwa jego folderu; sprzątanie obejmuje wyłącznie pozycje z manifestów Agentbox.
- Usunięcie projektu, odznaczenie pluginu Claude albo usunięcie jego definicji odinstalowuje plugin przez `claude plugin uninstall` — tylko plugin z biblioteki wybrany w tym projekcie; zainstalowanych ręcznie Agentbox nie rusza.
- Usunięty skill trafia do kosza biblioteki na 7 dni, a poprzednia wersja każdego pliku MCP zmienianego w projekcie — do `backups/mcp/` (20 kopii na plik, 0600).
- W szczegółach serwera przy zapisanej wartości wybierz **Do zmiennej…**. W CLI `agentbox mcp env <serwer> <klucz>` przenosi wskazany token z `mcp.json` do `~/.config/agentbox/mcp.env` (0600). Przy następnej synchronizacji projekty dostają odwołanie zamiast wartości. Sam wybierasz przenoszone pola.
- Hook uruchamia swoją komendę na tym Macu przy każdym wybranym zdarzeniu. Komendy hooków są zapisane w `catalog.json`, więc trafiają do Gita biblioteki. Nie wpisuj w nich tokenów. Codex prosi o zatwierdzenie nowego lub zmienionego hooka w `/hooks`. Agentbox nie zatwierdza hooków za użytkownika.
- Git biblioteki (`agentbox git …`) jest opcjonalny i obejmuje tylko `skills/`, `catalog.json` i `docs.json`. `mcp.json`, projekty, wybory i backupy nie trafiają do repozytorium.
