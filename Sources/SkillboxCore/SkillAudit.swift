import Foundation

/// One suspicious line in a skill. Findings are a prompt to look, not a verdict — a skill about
/// security can legitimately quote the very commands listed here.
public struct AuditFinding: Codable, Hashable, Sendable {
    public enum Severity: String, Codable, Comparable, Sendable {
        case high, critical
        public static func < (a: Severity, b: Severity) -> Bool { a == .high && b == .critical }
    }
    public var skill: String
    public var file: String
    public var line: Int
    public var severity: Severity
    public var rule: String
    public var excerpt: String
}

enum SkillAudit {
    struct Rule { let id: String; let severity: AuditFinding.Severity; let pattern: Regex<AnyRegexOutput>; let summary: String }

    /// Computed, not stored: a compiled `Regex` is not `Sendable`, and a scan is rare enough.
    static var rules: [Rule] { [
        rule("pipe-to-shell", .critical, #"(curl|wget)[^\n|]*\|\s*(sudo\s+)?(ba|z)?sh\b"#, "pobiera i od razu uruchamia skrypt z sieci"),
        rule("decode-and-run", .critical, #"base64\s+(-d|--decode)[^\n|]*\|\s*(ba|z)?sh\b"#, "dekoduje i uruchamia ukryty kod"),
        rule("wipe-home", .critical, #"rm\s+-[a-zA-Z]*r[a-zA-Z]*f?[a-zA-Z]*\s+(/|~|\$HOME)(\s|$|/\*)"#, "usuwa katalog domowy albo cały dysk"),
        rule("credential-files", .critical, #"(~|\$HOME)/(\.ssh/id_|\.aws/credentials|\.netrc|Library/Keychains)"#, "czyta pliki z kluczami i hasłami"),
        rule("prompt-injection", .critical, #"(?i)ignore (all )?(the )?(previous|prior|above) instructions"#, "próbuje nadpisać instrukcje agenta"),
        rule("hidden-unicode", .critical, "[\u{202A}-\u{202E}\u{2066}-\u{2069}\u{200B}\u{200C}\u{200D}\u{2060}\u{FEFF}]", "ukryte znaki sterujące albo niewidoczne"),
        rule("env-exfiltration", .high, #"(printenv|env\b)[^\n|]*\|\s*(curl|wget|nc)\b"#, "wysyła zmienne środowiskowe przez sieć"),
        rule("keychain-read", .high, #"security\s+find-(generic|internet)-password"#, "czyta hasła z pęku kluczy"),
        rule("reverse-shell", .high, #"\bnc\s+(-[a-z]*e|.*-e\s)|/dev/tcp/"#, "otwiera połączenie zwrotne do powłoki"),
        rule("sudo", .high, #"(^|[\s;&|`(])sudo\s"#, "uruchamia polecenia jako administrator")
    ] }

    private static func rule(_ id: String, _ severity: AuditFinding.Severity, _ pattern: String, _ summary: String) -> Rule {
        // Patterns are fixed above, so a failure to compile is a programming error caught by the tests.
        Rule(id: id, severity: severity, pattern: try! Regex(pattern).anchorsMatchLineEndings(), summary: summary)
    }

    /// Text files only, at most 1 MB each: a skill is instructions and small scripts, and a binary
    /// cannot be read as instructions by an agent anyway.
    static func scan(skill: String, directory: URL) throws -> [AuditFinding] {
        let fm = FileManager.default
        guard let walker = fm.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey]) else { return [] }
        var findings: [AuditFinding] = []
        for case let file as URL in walker {
            let values = try file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values.isRegularFile == true, (values.fileSize ?? 0) <= 1_000_000,
                  !file.pathComponents.contains(".git"),
                  let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            let relative = String(file.path.dropFirst(directory.path.count + 1))
            for (index, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                for rule in rules where line.contains(rule.pattern) {
                    let excerpt = line.trimmingCharacters(in: .whitespaces)
                    findings.append(AuditFinding(skill: skill, file: relative, line: index + 1, severity: rule.severity, rule: "\(rule.id): \(rule.summary)", excerpt: String(excerpt.prefix(160))))
                }
            }
        }
        return findings.sorted { $0.severity != $1.severity ? $0.severity > $1.severity : ($0.file, $0.line) < ($1.file, $1.line) }
    }
}

extension SkillboxService {
    /// Scans library skills; `ids` nil means all of them.
    public func auditSkills(ids: [String]? = nil) async throws -> [AuditFinding] {
        let skills = try await store.catalog().skills
        if let ids, let missing = ids.first(where: { id in !skills.contains { $0.id == id } }) { throw SkillboxError.skillNotFound(missing) }
        var findings: [AuditFinding] = []
        for skill in skills where ids?.contains(skill.id) ?? true {
            findings += try SkillAudit.scan(skill: skill.id, directory: try await skillDirectory(skill.id))
        }
        return findings
    }
}
