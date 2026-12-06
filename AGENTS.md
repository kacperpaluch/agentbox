# AGENTS.md

## Project overview

Agentbox is a native macOS 14+ application and CLI written in Swift 6. It manages a shared library of AI skills and MCP server configurations for Claude Code, Codex, OpenCode, and Mistral Vibe.

The application prepares files and directories for those clients. It does not run MCP servers, perform OAuth, or replace the clients themselves.

## Repository map

- `Sources/SkillboxCore/` — models, persistence, imports, rendering, synchronization, local backups and recovery snapshots, and external process execution.
- `Sources/SkillboxApp/` — SwiftUI/AppKit macOS interface.
- `Sources/SkillboxCLI/` — the `agentbox` executable; the commands themselves are `Sources/SkillboxCore/CommandLine*.swift`, one file per group, with the command list in `CommandLine+Help.swift`.
- `Tests/SkillboxCoreTests/` — integration-style core tests and golden fixtures.
- `Tests/SkillboxAppTests/` — tests for the window's own logic (`AppModel`, `LibraryWatcher`), driving a real service on a temporary library. Never point them at the real one.
- `Resources/` — application metadata and icons.
- `scripts/` — application and DMG build scripts.
- `docs/USER_GUIDE.md` — user-facing behavior and recovery instructions.
- `CHANGELOG.md` — release history in Keep a Changelog format.

## Build and test

Run the full test suite after changing Swift code:

```bash
env CLANG_MODULE_CACHE_PATH="$PWD/.build/ModuleCache" \
  SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/ModuleCache" \
  swift test --disable-sandbox
```

Build the release application with:

```bash
env CLANG_MODULE_CACHE_PATH="$PWD/.build/ModuleCache" \
  SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/ModuleCache" \
  swift build -c release --product AgentboxApp --disable-sandbox
```

Build a distributable image only when requested:

```bash
./scripts/build-dmg.sh
hdiutil verify dist/Agentbox-<version>.dmg
```

The DMG build script removes older local `Agentbox-*.dmg` files before creating the current version. Do not accumulate stale release artifacts in `dist/`.

Do not commit `.build/` or generated `dist/` artifacts. DMG files belong in GitHub Releases unless the user explicitly requests otherwise.

## Architecture rules

- Keep reusable business logic in `SkillboxCore`; do not place persistence or synchronization logic in SwiftUI views.
- `AppModel` owns the order of an action, the reload that follows it and what the user is told; that logic belongs in `Tests/SkillboxAppTests`, not in a view.
- Preserve actor isolation for `SkillboxStore` and `SkillboxService`.
- Keep the core Foundation-based where practical. AppKit-specific code belongs in `SkillboxApp`.
- Prefer small, explicit models over untyped dictionaries except at JSON/TOML serialization boundaries.
- Keep CLI and GUI behavior consistent when they expose the same operation.
- Every window action that changes data gets a CLI command in the same change. Its logic lives in `SkillboxCore` and both sides call it; an `AppModel` method that does more than order, reload and report is logic in the wrong place. Register the command in `AgentboxCommand.commands` — group help, `--help` and the zsh completion are generated from that list — and test it in `CommandLineParityTests`. The 0.44.0 audit found a dozen settings only the window could change; the 0.47.0–0.49.0 simplification removed the folder-inheritance switch and the per-project client choice, so the shared rules are now fewer.
- The library folder has one record: `~/.config/agentbox/root`, read by the window and the CLI alike, overridden only by `SKILLBOX_HOME`. Do not add a second one.

## Data compatibility

- Existing MVP libraries must remain readable. The default data directory intentionally retains the legacy name `~/Library/Application Support/Skillbox`.
- Treat changes to `Catalog`, `LocalConfiguration`, `MCPConfiguration`, `DocsConfiguration`, and persisted nested models as schema changes.
- When adding persisted fields, provide backward-compatible decoding through defaults, optionals, or an explicit migration.
- Do not silently discard malformed or unknown user data.
- Preserve atomic writes and create recovery snapshots before mutating library metadata.
- Git for the library is opt-in (`agentbox git init|push|pull|status`, 0.54.0) and its `.gitignore` is an allow-list Agentbox writes: only `skills/`, `catalog.json` and `docs.json` are tracked. `projects.local.json` and `selections.json` describe this Mac, `mcp.json`/`mcp-secrets.json` hold tokens, and anything else in the folder (a hand-made `mcp.json.bak`) stays out by default. Do not widen the allow-list without deciding what the new file can expose. `git pull` refuses local changes, takes a snapshot first and resets if the result does not validate.
- Recovery is `backups/full/`, `.agentbox-snapshots/`, `.agentbox-trash/` (deleted skills with their catalog records, 7 days) and `backups/mcp/` (the previous version of each client MCP file Agentbox replaced, 20 per file). A skill deletion moves the folder into the trash; do not reintroduce a removal that cannot be undone.

## Secrets and MCP safety

- `mcp-secrets.json` (written by versions up to 0.18.0) and `mcp.json` are local and excluded from Git, but neither is encrypted. Do not describe either as encrypted or Keychain-backed.
- Never log, commit, or include actual API keys and MCP tokens in fixtures, errors, documentation, or release notes.
- Snapshots and full backups *do* copy `mcp.json`, which since 0.18.0 can hold a token — that is deliberate, because a recovery that dropped the MCP configuration would be no recovery at all. The rule those copies must satisfy is the one above them: 0600 on every copy, 0700 on the directories, and nothing leaves this Mac. Do not write "sekrety nigdy nie trafiają do snapshotów"; it is not true, and pretending otherwise is how the protection stopped being applied in the first place.
- Imported MCP values are classified two ways today: a `${VAR}` value becomes a reference to a system variable, everything else is stored as a local value **inside `mcp.json`**. The separate "local secret" class was dropped in 0.18.0. Do not describe a third option that no longer exists, and do not move values into `mcp-secrets.json` automatically — an automatic decision about what is a secret is exactly what the removed classification existed to avoid.
- Because `mcp.json` can therefore hold a token, it is treated as secret-bearing wherever it is written or copied: 0600 on the file, 0700 on `.agentbox-snapshots/` and `backups/`, and the same on every copy inside them. `Store.restrictIfSensitive` is the single place that decides this; new files that can hold user values belong on its list.
- The operation history (`~/Library/Application Support/Agentbox/operation-log.json`, written by `OperationLogFile`) quotes error messages, which can quote configuration. It is 0600 in a 0700 folder and lives outside the library on purpose: a file written inside the watched library would wake the watcher, whose reload can record an entry and write it again.
- Treat automatic secret detection as a suggestion, not an authoritative decision. `agentbox mcp env <server> <key>` moves only the value the user names into `~/.config/agentbox/mcp.env` (0600 in 0700) and leaves a `${VAR}` reference; nothing converts values on its own.
- `backups/mcp/` copies of project MCP files can hold tokens: 0600 files in 0700 folders, written by `MCPHistory`, never leaving this Mac.
- Preserve manual MCP entries in project files. A naming conflict with an unmanaged entry must stop synchronization instead of overwriting it.
- Generated project configurations may contain resolved secrets. Maintain `.git/info/exclude` protection and visible warnings, while remembering that already tracked files are not protected by exclude rules.

## Failure handling

These rules exist because a review of 0.24.0 found the same mistake in a dozen places: the codebase has the right rules and applies them unevenly.

- A value read from disk that cannot be parsed is an error, never an empty value. `(try? String(contentsOf:)) ?? ""` turned an unreadable `AGENTS.md` into "this file should not exist" and deleted it.
- Identifiers that arrive from a file — a manifest, an imported configuration — are input, not data Agentbox wrote. Validate them before they reach a path, and refuse the whole operation instead of silently ignoring the bad entry.
- Read and validate everything an operation needs *before* the first destructive step, so a failure halfway leaves nothing behind.
- A failed rollback must be reported together with the error that caused it, and must keep whatever copy it was restoring from. `RollbackReport` is the one implementation of that rule — a new place that undoes a half-finished write uses it rather than its own `try?`.
- Reading one of the user's files in order to rewrite it goes through `SkillboxService.existingText`, which refuses a file it cannot decode. Anything else silently replaces content Agentbox did not understand.
- Paths built from data on disk are checked after symlinks are resolved, not by their spelling. A validated name inside a symlinked directory still lands outside the project.
- A test proves the effect, not the implementation. Asking the same helper that produced the value whether the value is right is how a broken exclude path passed its own test; ask Git, the file system, or the public operation instead.
- `try?` on the app side must never turn a thrown error into a successful-looking result. A UI action that a sheet waits on returns whether it succeeded (`performing`), and the sheet closes only then.

## Synchronization invariants

- Preview must be computed before modifying a project.
- `Synchronizuj wszystko` must remain transactional across skills and MCP files.
- Back up every managed target before replacement and roll back all earlier changes if a later write fails.
- Update manifests only after their corresponding writes succeed.
- Do not ignore file-removal or replacement errors.
- Never delete directories that are not listed in an Agentbox manifest.
- Never overwrite or remove work done in a project: a managed skill copy, MCP entry or `AGENTS.md` that holds neither what Agentbox last wrote nor what it would write now stops the synchronization, unless the user chose `--overwrite`. A new kind of managed file needs a recorded digest and the same check.
- A project's skills go to `.claude/skills` and the shared `.agents/skills`; resolve folders through `SkillboxService.skillTargets`, never per client. Agentbox does not write a project's `CLAUDE.md`.
- The rollback copy taken before a project write is transient: it lives in a temporary directory and is removed once the operation ends, successfully or not. Agentbox keeps no backup history inside project folders — the library is the source of truth and `unsyncProject` plus a re-sync reproduces any project state. After a successful write the previous client MCP files are copied to `<library>/backups/mcp/`, outside the project; `mcp restore` puts one back and the next sync treats it as changed in the project.
- An unmanaged MCP entry identical to what Agentbox would write (JSON clients) is taken over instead of blocking; a different one still stops the sync. TOML clients keep the conflict, because taking over would mean rewriting the user's text outside the managed block.
- Add a regression test whenever synchronization ownership, backup, rollback, or manifest behavior changes.

## Testing expectations

- Add or update tests for every change to parsing, persisted data, synchronization, backup, or MCP rendering.
- Use temporary directories; tests must not read or modify the user's real Agentbox library.
- Use fake values such as `dummy-secret` in fixtures.
- Keep golden MCP fixtures for Claude, Codex, and OpenCode aligned with renderer behavior.
- Test failure and rollback paths, not only successful writes.
- Before a release, require all tests to pass, a successful release build, `git diff --check`, DMG verification, and a secret scan.

- A change to a view is checked by looking at it, not only by tests: run `SKILLBOX_HOME=<temporary library> .build/release/AgentboxApp` and look at every view the change touches, including the transitions (switching a grouping, collapsing, selecting). In 0.44.0 the skill list drew rows over each other while its tests, which counted rows, passed. `SKILLBOX_HOME` keeps the run away from the real library and the operation history — but not from the user's home directories, which `Ten Mac` writes. Synchronizing it from a test library would remove the real library's skills from `~/.claude/skills`, so `SkillboxService.requireUserDirectoriesWritable` refuses it in the window and in `sync global` while the variable is set. Keep any new path that writes user directories behind the same check, and give it a `home` parameter so its tests never touch the real one.

## UI and error handling

- Keep destructive actions behind a confirmation dialog.
- Do not dismiss an editor or preview before an asynchronous save has reported success.
- Errors must remain available in operation history even when a temporary toast disappears.
- Show the exact target paths and planned additions, updates, and removals before synchronization.
- Preserve Polish as the current product-interface and user-documentation language.

## Documentation and releases

- Update `README.md` and `docs/USER_GUIDE.md` when user-visible behavior changes.
- Add user-visible changes to the `Unreleased` section of `CHANGELOG.md`.
- For a release, move changelog entries under the new version and date, update both version fields in `Resources/Info.plist`, and ensure the DMG filename matches the version.
- Use Markdown release notes from a file or real newline characters; never publish literal `\n` sequences.
- Keep `appcast.xml` aligned with the newest GitHub Release, sign every update archive with the Sparkle EdDSA key stored in Keychain, and never export or commit the private key.
- Do not commit, tag, push, create a GitHub Release, or upload artifacts unless the user explicitly requests it.

## Code review rules

- Flag any path that can expose a secret through Git, logs, snapshots, previews without warning, or test fixtures.
- Flag persistence changes that cannot decode existing MVP data.
- Flag synchronization paths that can leave partial writes or update a manifest after a failed file operation.
- Flag deletion based only on a computed path rather than an Agentbox-owned manifest.
- Flag release changes where `Info.plist`, `CHANGELOG.md`, the Git tag, and DMG filename disagree.
