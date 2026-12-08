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
    struct Rule { let id: String; let severity: AuditFinding.Severity; let pattern: NSRegularExpression; let summary: String }

    /// `NSRegularExpression` over a whole file, not Swift's `Regex` line by line: the latter took two
    /// minutes for a library of seventy skills, and the skill table audits on every reload.
    nonisolated(unsafe) static let rules: [Rule] = [
        rule("pipe-to-shell", .critical, #"(curl|wget)[^\n|]*\|\s*(sudo\s+)?(ba|z)?sh\b"#, "pobiera i od razu uruchamia skrypt z sieci"),
        rule("decode-and-run", .critical, #"base64\s+(-d|--decode)[^\n|]*\|\s*(ba|z)?sh\b"#, "dekoduje i uruchamia ukryty kod"),
        rule("wipe-home", .critical, #"rm\s+-[a-zA-Z]*r[a-zA-Z]*f?[a-zA-Z]*\s+(/|~|\$HOME)(\s|$|/\*)"#, "usuwa katalog domowy albo cały dysk"),
        rule("credential-files", .critical, #"(~|\$HOME)/(\.ssh/id_|\.aws/credentials|\.netrc|Library/Keychains)"#, "czyta pliki z kluczami i hasłami"),
        rule("prompt-injection", .critical, #"(?i)ignore (all )?(the )?(previous|prior|above) instructions"#, "próbuje nadpisać instrukcje agenta"),
        // Joiners (U+200C, U+200D) belong to the letter before them in scripts such as Sinhala or
        // Persian; only one opening a line hides anything. The Swift `Regex` this replaced matched
        // whole characters and so never saw a joiner inside one — this keeps that answer.
        rule("hidden-unicode", .critical, "[\u{202A}-\u{202E}\u{2066}-\u{2069}\u{200B}\u{2060}\u{FEFF}]|^[\u{200C}\u{200D}]", "ukryte znaki sterujące albo niewidoczne"),
        rule("env-exfiltration", .high, #"(printenv|env\b)[^\n|]*\|\s*(curl|wget|nc)\b"#, "wysyła zmienne środowiskowe przez sieć"),
        rule("keychain-read", .high, #"security\s+find-(generic|internet)-password"#, "czyta hasła z pęku kluczy"),
        rule("reverse-shell", .high, #"\bnc\s+(-[a-z]*e|.*-e\s)|/dev/tcp/"#, "otwiera połączenie zwrotne do powłoki"),
        rule("sudo", .high, #"(^|[\s;&|`(])sudo\s"#, "uruchamia polecenia jako administrator")
    ]

    private static func rule(_ id: String, _ severity: AuditFinding.Severity, _ pattern: String, _ summary: String) -> Rule {
        // Patterns are fixed above, so a failure to compile is a programming error caught by the tests.
        Rule(id: id, severity: severity, pattern: try! NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]), summary: summary)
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
            findings += scan(skill: skill, file: String(file.path.dropFirst(directory.path.count + 1)), text: text)
        }
        return sorted(findings)
    }

    /// The same scan over a tree held in memory — an update's new version, before it is accepted.
    static func scan(skill: String, tree: SkillTree) -> [AuditFinding] {
        sorted(tree.entries.sorted { $0.key < $1.key }.flatMap { path, entry -> [AuditFinding] in
            guard entry.kind == .file, entry.data.count <= 1_000_000, let text = entry.text else { return [] }
            return scan(skill: skill, file: path, text: text)
        })
    }

    /// One finding per rule and line, as before: the matches are mapped back to the lines they start on.
    private static func scan(skill: String, file: String, text: String) -> [AuditFinding] {
        let ns = text as NSString
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        // UTF-16 offset where each line starts, to turn a match location into a line number.
        var starts: [Int] = [], offset = 0
        for line in lines { starts.append(offset); offset += line.utf16.count + 1 }
        var findings: [AuditFinding] = []
        for rule in rules {
            var seen = Set<Int>()
            for match in rule.pattern.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                var low = 0, high = starts.count - 1
                while low < high { let mid = (low + high + 1) / 2; if starts[mid] <= match.range.location { low = mid } else { high = mid - 1 } }
                guard seen.insert(low).inserted else { continue }
                let excerpt = lines[low].trimmingCharacters(in: .whitespaces)
                findings.append(AuditFinding(skill: skill, file: file, line: low + 1, severity: rule.severity, rule: "\(rule.id): \(rule.summary)", excerpt: String(excerpt.prefix(160))))
            }
        }
        return findings
    }

    private static func sorted(_ findings: [AuditFinding]) -> [AuditFinding] {
        findings.sorted { $0.severity != $1.severity ? $0.severity > $1.severity : ($0.file, $0.line) < ($1.file, $1.line) }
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
