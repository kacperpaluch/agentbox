import Foundation

/// A quality problem in a skill: something that makes a client load it badly or pick it rarely.
/// Unlike the audit, nothing here is a danger — only a reason the skill works worse than it could.
public struct LintFinding: Codable, Hashable, Sendable {
    public enum Severity: String, Codable, Sendable { case warning, error }
    public var skill: String
    public var severity: Severity
    public var rule: String
    public var message: String
}

/// The front matter of a `SKILL.md`, as far as the checks and the listing estimate need it.
struct SkillFrontMatter {
    var name: String?
    var description: String?
    var whenToUse: String?
    var disablesModelInvocation = false
    var body: String

    /// Top-level `key: value` lines, a `>`/`|` block below a key, and quotes around a value. A file
    /// without a `---` block has no front matter: everything is body.
    init(_ text: String) {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---",
              let end = lines.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) else {
            body = text; return
        }
        var values: [String: String] = [:], key: String?
        for line in lines[1..<end] {
            if let first = line.first, first == " " || first == "\t" {
                if let key { values[key] = [values[key], line.trimmingCharacters(in: .whitespaces)].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " ") }
                continue
            }
            guard let colon = line.firstIndex(of: ":") else { key = nil; continue }
            let name = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            var value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if [">", "|", ">-", "|-"].contains(value) { value = "" }
            if value.count >= 2, let q = value.first, (q == "\"" || q == "'"), value.last == q { value = String(value.dropFirst().dropLast()) }
            values[name] = value; key = name
        }
        name = values["name"].flatMap { $0.isEmpty ? nil : $0 }
        description = values["description"].flatMap { $0.isEmpty ? nil : $0 }
        whenToUse = values["when_to_use"].flatMap { $0.isEmpty ? nil : $0 }
        disablesModelInvocation = values["disable-model-invocation"]?.lowercased() == "true"
        body = lines[(end + 1)...].joined(separator: "\n")
    }

    /// Characters of this skill in Claude Code's skill listing: its name, and `description` with
    /// `when_to_use` up to the per-skill cap. A skill the model may not call is not listed.
    var listingCharacters: Int {
        guard !disablesModelInvocation else { return 0 }
        let text = [description, whenToUse].compactMap { $0 }.joined(separator: " ")
        return (name?.count ?? 0) + min(text.count, SkillLint.claudeDescriptionCap)
    }
}

enum SkillLint {
    /// Claude Code shows at most this many characters of `description` and `when_to_use` per skill
    /// (`skillListingMaxDescChars`, code.claude.com/docs/en/settings-reference).
    static let claudeDescriptionCap = 1536

    static func check(skill: String, directory: URL) throws -> [LintFinding] {
        var findings: [LintFinding] = []
        func add(_ severity: LintFinding.Severity, _ rule: String, _ message: String) { findings.append(LintFinding(skill: skill, severity: severity, rule: rule, message: message)) }
        let text: String
        do { text = try String(contentsOf: directory.appending(path: "SKILL.md"), encoding: .utf8) } catch {
            add(.error, "unreadable-skill-file", "nie można odczytać SKILL.md: \(error.localizedDescription)")
            return findings
        }
        let front = SkillFrontMatter(text)
        if front.name == nil { add(.error, "missing-name", "brak pola name w nagłówku") }
        if let description = front.description {
            let length = description.count + (front.whenToUse.map { $0.count + 1 } ?? 0)
            if description.count < 50 { add(.warning, "description-too-short", "opis ma \(description.count) znaków — agent nie ma z czego wywnioskować, kiedy go użyć") }
            if length > claudeDescriptionCap { add(.warning, "description-over-cap", "opis ma \(length) znaków; Claude Code pokazuje \(claudeDescriptionCap), resztę ucina") }
            else if description.count > 1024 { add(.warning, "description-too-long", "opis ma \(description.count) znaków; specyfikacja skilli zaleca najwyżej 1024") }
            let trigger = (description + " " + (front.whenToUse ?? "")).range(of: #"(?i)\b(use|used|invoke|trigger)\b[^.]{0,40}\b(when|for|if|whenever)\b|\bwhen\b|\bużyj|\bużywaj|\bgdy\b|\bkiedy\b|\bprzy\b"#, options: .regularExpression)
            if trigger == nil { add(.warning, "no-trigger-phrase", "opis nie mówi, kiedy użyć skilla (np. „Use when…”, „Użyj, gdy…”)") }
        } else { add(.error, "missing-description", "brak pola description — agent nie wie, kiedy użyć skilla") }
        let body = front.body.trimmingCharacters(in: .whitespacesAndNewlines)
        if body.isEmpty { add(.error, "empty-body", "brak treści pod nagłówkiem") }
        let lines = body.split(separator: "\n", omittingEmptySubsequences: false).count
        if lines > 500 { add(.warning, "body-too-long", "treść ma \(lines) linii; szczegóły przenieś do plików w references/") }
        if body.count / 4 > 5000 { add(.warning, "body-over-token-budget", "treść to ok. \(body.count / 4) tokenów; specyfikacja skilli zaleca najwyżej 5000") }
        let hidden = (try FileManager.default.contentsOfDirectory(atPath: directory.path))
            .filter { $0.hasPrefix(".") && ![".DS_Store", ".git", ".gitignore", ".skillbox.json"].contains($0) }.sorted()
        if !hidden.isEmpty { add(.warning, "hidden-files", "ukryte pliki trafią do projektów razem ze skillem: \(hidden.joined(separator: ", "))") }
        return findings
    }
}

extension SkillboxService {
    /// Quality checks of library skills; `ids` nil means all of them.
    public func lintSkills(ids: [String]? = nil) async throws -> [LintFinding] {
        let skills = try await store.catalog().skills
        if let ids, let missing = ids.first(where: { id in !skills.contains { $0.id == id } }) { throw SkillboxError.skillNotFound(missing) }
        var findings: [LintFinding] = []
        for skill in skills.sorted(by: { $0.id < $1.id }) where ids?.contains(skill.id) ?? true {
            findings += try SkillLint.check(skill: skill.id, directory: try await skillDirectory(skill.id))
        }
        return findings
    }
}
