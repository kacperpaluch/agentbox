import Foundation

public struct LibraryGitStatus: Codable, Sendable {
    public var initialized: Bool
    public var branch: String?
    public var remote: String?
    /// Files changed and not yet committed.
    public var changes: Int
    /// Commits not yet pushed; `nil` without a remote branch to compare with.
    public var ahead: Int?
}

/// Opt-in Git for the library, so skills and documents can follow the user to another Mac.
///
/// What goes in was decided first, as `AGENTS.md` asks: an allow-list, not a deny-list. Only
/// `skills/`, `catalog.json` and `docs.json` are tracked. `projects.local.json` and `selections.json`
/// describe this Mac, `mcp.json` holds tokens, and anything else a user leaves in the folder — a
/// `mcp.json.bak` copied by hand — stays out without anyone having to think of it.
extension SkillboxService {
    static let gitignoreMarker = "# Agentbox: do Gita trafiają tylko skille i dokumenty"
    static let gitignore = """
    \(gitignoreMarker). Reszta opisuje ten Mac albo trzyma tokeny (mcp.json).
    /*
    !/.gitignore
    !/skills/
    !/catalog.json
    !/docs.json
    .DS_Store

    """

    private nonisolated func git(_ arguments: [String]) throws -> String {
        try ProcessRunner.run("/usr/bin/git", arguments, cwd: store.root)
    }

    public func libraryGitStatus() async throws -> LibraryGitStatus {
        guard FileManager.default.fileExists(atPath: store.root.appending(path: ".git").path) else {
            return LibraryGitStatus(initialized: false, branch: nil, remote: nil, changes: 0, ahead: nil)
        }
        let branch = try? git(["rev-parse", "--abbrev-ref", "HEAD"])
        let remote = try? git(["remote", "get-url", "origin"])
        let changes = try git(["status", "--porcelain"]).split(separator: "\n").count
        let ahead = (try? git(["rev-list", "--count", "@{upstream}..HEAD"])).flatMap { Int($0) }
        return LibraryGitStatus(initialized: true, branch: branch, remote: remote.map(ProcessRunner.redacted), changes: changes, ahead: ahead)
    }

    /// Makes the library a repository with the allow-list above and a first commit; `remote`
    /// becomes `origin`. An existing repository only gets the remote set.
    public func initLibraryGit(remote: String?) async throws {
        let fm = FileManager.default
        let ignore = store.root.appending(path: ".gitignore")
        if fm.fileExists(atPath: ignore.path) {
            guard try Self.existingText(at: ignore).contains(Self.gitignoreMarker) else {
                throw SkillboxError.invalidInput("\(ignore.path) nie pochodzi od Agentboxa — usuń go albo dopisz reguły ręcznie, zanim włączysz Gita")
            }
        } else {
            try Self.gitignore.write(to: ignore, atomically: true, encoding: .utf8)
        }
        if !fm.fileExists(atPath: store.root.appending(path: ".git").path) {
            _ = try git(["init", "-b", "main"])
        }
        if let remote {
            if (try? git(["remote", "get-url", "origin"])) == nil { _ = try git(["remote", "add", "origin", remote]) }
            else { _ = try git(["remote", "set-url", "origin", remote]) }
        }
        _ = try git(["add", "-A"])
        if try !git(["status", "--porcelain"]).isEmpty { _ = try git(["commit", "-m", "Agentbox: biblioteka"]) }
    }

    /// Commits what changed and pushes. Returns whether there was anything to commit.
    @discardableResult
    public func pushLibraryGit(message: String?) async throws -> Bool {
        let status = try await libraryGitStatus()
        guard status.initialized else { throw SkillboxError.invalidInput("biblioteka nie jest repozytorium — najpierw `agentbox git init <adres>`") }
        guard status.remote != nil else { throw SkillboxError.invalidInput("brak zdalnego repozytorium — `agentbox git init <adres>` je ustawi") }
        _ = try git(["add", "-A"])
        let committed = try !git(["status", "--porcelain"]).isEmpty
        if committed { _ = try git(["commit", "-m", message ?? "Agentbox: zmiany w bibliotece"]) }
        _ = try git(["push", "-u", "origin", "HEAD"])
        return committed
    }

    /// Fast-forwards to the remote. Refuses local changes rather than merging them away, takes a
    /// snapshot first, and goes back to the previous commit if the result is not a library this
    /// version can read.
    public func pullLibraryGit() async throws {
        let status = try await libraryGitStatus()
        guard status.initialized, status.remote != nil else { throw SkillboxError.invalidInput("biblioteka nie ma zdalnego repozytorium — `agentbox git init <adres>`") }
        guard status.changes == 0 else { throw SkillboxError.invalidInput("biblioteka ma niezapisane zmiany — najpierw `agentbox git push`") }
        try await store.takeSnapshot()
        let before = try git(["rev-parse", "HEAD"])
        _ = try git(["pull", "--ff-only", "origin", status.branch ?? "main"])
        do { try await validateLibrary() } catch {
            var report = RollbackReport()
            report.attempt("git reset") { _ = try git(["reset", "--hard", before]) }
            throw report.error(after: error, keeping: nil)
        }
    }
}
