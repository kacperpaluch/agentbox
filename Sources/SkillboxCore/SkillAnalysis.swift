import Foundation

/// How often a skill was invoked, read from Claude Code's and Codex's session logs.
public struct SkillUsage: Codable, Hashable, Sendable {
    public var count: Int
    public var lastUsed: Date?
}

/// One place that receives skills — a project or this Mac — with what its skills cost every session.
public struct PlaceAnalysis: Codable, Hashable, Sendable {
    public struct Item: Codable, Hashable, Sendable {
        public var skill: String
        /// Estimated tokens of the name and description, which the client loads into every session.
        public var tokens: Int
        public var usage: SkillUsage
    }
    public var place: String
    public var path: String?
    public var skills: [Item]
    /// Characters of Claude Code's skill listing in a session here: this Mac's skills and, in a
    /// project, its own — names and descriptions, each description up to Claude Code's cap.
    public var listingCharacters = 0
    /// Claude Code's budget for that listing; over it, the least-used skills lose their descriptions.
    public var listingLimit = 0
    public var tokens: Int { skills.reduce(0) { $0 + $1.tokens } }
    public var unused: [String] { skills.filter { $0.usage.count == 0 }.map(\.skill) }
    public var isOverListingLimit: Bool { listingLimit > 0 && listingCharacters > listingLimit }

    enum CodingKeys: String, CodingKey { case place, path, skills, tokens, unused, listingCharacters, listingLimit }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(place, forKey: .place); try c.encodeIfPresent(path, forKey: .path); try c.encode(skills, forKey: .skills)
        try c.encode(tokens, forKey: .tokens); try c.encode(unused, forKey: .unused)
        try c.encode(listingCharacters, forKey: .listingCharacters); try c.encode(listingLimit, forKey: .listingLimit)
    }
    public init(place: String, path: String?, skills: [Item]) { self.place = place; self.path = path; self.skills = skills }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        place = try c.decode(String.self, forKey: .place); path = try c.decodeIfPresent(String.self, forKey: .path); skills = try c.decode([Item].self, forKey: .skills)
        listingCharacters = try c.decodeIfPresent(Int.self, forKey: .listingCharacters) ?? 0
        listingLimit = try c.decodeIfPresent(Int.self, forKey: .listingLimit) ?? 0
    }
}

enum SkillUsageLog {
    /// One use: which skill, when, and in which folder the session ran.
    struct Event { let skill: String; let date: Date; let cwd: String? }

    /// Skill invocations in `<home>/.claude/projects/*/*.jsonl` from the last `days` days: the
    /// agent's `Skill` tool calls and the user's `/skill` commands. Only lines that mention either
    /// are decoded — the logs run to gigabytes.
    static func events(home: URL, days: Int, now: Date = .now) throws -> [Event] {
        let fm = FileManager.default
        let root = home.appending(path: ".claude/projects")
        guard fm.fileExists(atPath: root.path) else { return [] }
        let since = now.addingTimeInterval(-Double(days) * 86_400)
        let toolMarker = Data(#""name":"Skill""#.utf8), commandMarker = Data("<command-name>/".utf8)
        let fractional = ISO8601DateFormatter(); fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        var events: [Event] = []
        for folder in try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) where folder.hasDirectoryPath {
            for file in try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey]) where file.pathExtension == "jsonl" {
                guard (try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? .distantPast) >= since else { continue }
                let data = try Data(contentsOf: file, options: .mappedIfSafe)
                for line in data.split(separator: 0x0A) where line.range(of: toolMarker) != nil || line.range(of: commandMarker) != nil {
                    guard let object = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                          let stamp = object["timestamp"] as? String, let date = fractional.date(from: stamp) ?? plain.date(from: stamp), date >= since else { continue }
                    let cwd = object["cwd"] as? String
                    let message = object["message"] as? [String: Any]
                    if object["type"] as? String == "assistant", let content = message?["content"] as? [[String: Any]] {
                        for item in content where item["type"] as? String == "tool_use" && item["name"] as? String == "Skill" {
                            if let skill = (item["input"] as? [String: Any])?["skill"] as? String { events.append(Event(skill: skill, date: date, cwd: cwd)) }
                        }
                    } else if object["type"] as? String == "user", let text = message?["content"] as? String,
                              let match = text.firstMatch(of: /<command-name>\/([^<\s]+)<\/command-name>/) {
                        events.append(Event(skill: String(match.output.1), date: date, cwd: cwd))
                    }
                }
            }
        }
        return events
    }

    /// Skills Codex read in `<home>/.codex/sessions/**/*.jsonl`: a command whose parsed form reads
    /// a `…/<skill>/SKILL.md`. Codex has no skill tool; reading the file is how it uses one.
    static func codexEvents(home: URL, days: Int, now: Date = .now) throws -> [Event] {
        let fm = FileManager.default
        let root = home.appending(path: ".codex/sessions")
        guard fm.fileExists(atPath: root.path) else { return [] }
        let since = now.addingTimeInterval(-Double(days) * 86_400)
        let marker = Data(#""parsed_cmd""#.utf8), skillFile = Data("SKILL.md".utf8)
        let fractional = ISO8601DateFormatter(); fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        var events: [Event] = [], seen = Set<String>()
        let walker = fm.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey])
        while let file = walker?.nextObject() as? URL {
            guard file.pathExtension == "jsonl",
                  (try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? .distantPast) >= since else { continue }
            let data = try Data(contentsOf: file, options: .mappedIfSafe)
            for line in data.split(separator: 0x0A) where line.range(of: marker) != nil && line.range(of: skillFile) != nil {
                guard let object = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                      let stamp = object["timestamp"] as? String, let date = fractional.date(from: stamp) ?? plain.date(from: stamp), date >= since,
                      let payload = object["payload"] as? [String: Any] else { continue }
                // Newer logs nest the command in `item`; older ones put it in the payload itself.
                let command = payload["item"] as? [String: Any] ?? payload
                guard let parsed = command["parsed_cmd"] as? [[String: Any]] else { continue }
                // The same command appears when it starts and when it ends.
                if let id = command["id"] as? String ?? command["call_id"] as? String, !seen.insert(id).inserted { continue }
                let cwd = (command["cwd"] as? String).map { $0.hasPrefix("file://") ? (URL(string: $0)?.path ?? $0) : $0 }
                for part in parsed where part["type"] as? String == "read" {
                    guard let path = part["path"] as? String, path.hasSuffix("/SKILL.md") else { continue }
                    let skill = URL(fileURLWithPath: path).deletingLastPathComponent().lastPathComponent
                    events.append(Event(skill: skill, date: date, cwd: cwd))
                }
            }
        }
        return events
    }

    /// Claude Code and Codex together: a use is a use, whichever client made it.
    static func allEvents(home: URL, days: Int) throws -> [Event] {
        try events(home: home, days: days) + codexEvents(home: home, days: days)
    }

    /// Claude Code's budget for the skill listing, in characters: a share of the context window
    /// (`skillListingBudgetFraction`, 1% by default), at a 200K window and four characters per token.
    static func claudeListingLimit(home: URL) -> Int {
        let settings = home.appending(path: ".claude/settings.json")
        let object = (try? Data(contentsOf: settings)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        let fraction = (object?["skillListingBudgetFraction"] as? NSNumber)?.doubleValue ?? 0.01
        return Int(fraction * 200_000 * 4)
    }

    /// `plugin:skill` and a bare `skill` both count for the library skill `skill`.
    static func matches(_ logged: String, _ skill: String) -> Bool {
        logged == skill || logged.hasSuffix(":" + skill)
    }
}

extension SkillboxService {
    /// Estimated tokens a client loads for a skill in every session: its front matter, where the
    /// name and description live. Four characters per token is the usual rough measure.
    func skillContextTokens(_ id: String) async throws -> Int {
        let file = try await skillDirectory(id).appending(path: "SKILL.md")
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return 0 }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---",
              let end = lines.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) else { return 0 }
        return max(1, lines[1..<end].joined(separator: "\n").count / 4)
    }

    /// What each project and this Mac load, and how often those skills were used in `days` days.
    /// A project counts uses from sessions started inside its folder; this Mac counts all of them.
    public func analyzeSkills(home: URL = FileManager.default.homeDirectoryForCurrentUser, days: Int = 30) async throws -> [PlaceAnalysis] {
        let events = try SkillUsageLog.allEvents(home: home, days: days)
        let limit = SkillUsageLog.claudeListingLimit(home: home)
        var listing: [String: Int] = [:]
        for id in try await store.catalog().skills.map(\.id) { listing[id] = try await skillListingCharacters(id) }
        let characters = listing
        func listed(_ ids: [String]) -> Int { Set(ids).reduce(0) { $0 + (characters[$1] ?? 0) } }
        let config = try await store.configuration()
        func usage(_ skill: String, under path: String?) -> SkillUsage {
            let hits = events.filter { event in
                SkillUsageLog.matches(event.skill, skill)
                    && (path == nil || event.cwd == path || event.cwd?.hasPrefix(path! + "/") == true)
            }
            return SkillUsage(count: hits.count, lastUsed: hits.map(\.date).max())
        }
        func items(_ ids: [String], path: String?) async throws -> [PlaceAnalysis.Item] {
            var result: [PlaceAnalysis.Item] = []
            for id in ids.sorted() { result.append(.init(skill: id, tokens: try await skillContextTokens(id), usage: usage(id, under: path))) }
            return result
        }
        let global = config.storedSelection(for: .global).skillIDs
        var mac = PlaceAnalysis(place: "Ten Mac", path: nil, skills: try await items(global, path: nil))
        mac.listingCharacters = listed(global); mac.listingLimit = limit
        var places = [mac]
        for project in config.resolvedProjects.sorted(by: { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) {
            let ids = config.storedSelection(for: .project(project.id)).skillIDs
            var place = PlaceAnalysis(place: project.name, path: project.path, skills: try await items(ids, path: project.path))
            // A session in the project lists this Mac's skills too.
            place.listingCharacters = listed(global + ids); place.listingLimit = limit
            places.append(place)
        }
        return places
    }

    /// Characters a skill adds to Claude Code's skill listing; 0 for one it does not list.
    func skillListingCharacters(_ id: String) async throws -> Int {
        let file = try await skillDirectory(id).appending(path: "SKILL.md")
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return 0 }
        return SkillFrontMatter(text).listingCharacters
    }

    /// Uses per skill id, read without the service actor: the logs take seconds to read, and the
    /// window asks for them in the background while everything else goes on.
    public static func usageCounts(ids: [String], home: URL, days: Int = 30) throws -> [String: SkillUsage] {
        let events = try SkillUsageLog.allEvents(home: home, days: days)
        return Dictionary(ids.map { id in
            let hits = events.filter { SkillUsageLog.matches($0.skill, id) }
            return (id, SkillUsage(count: hits.count, lastUsed: hits.map(\.date).max()))
        }, uniquingKeysWith: { a, _ in a })
    }

    /// Library skills with their use across all sessions — the ones nobody calls are candidates to drop.
    public func skillUsage(home: URL = FileManager.default.homeDirectoryForCurrentUser, days: Int = 30) async throws -> [(skill: String, usage: SkillUsage)] {
        let events = try SkillUsageLog.allEvents(home: home, days: days)
        return try await store.catalog().skills.map { skill in
            let hits = events.filter { SkillUsageLog.matches($0.skill, skill.id) }
            return (skill.id, SkillUsage(count: hits.count, lastUsed: hits.map(\.date).max()))
        }.sorted { $0.usage.count != $1.usage.count ? $0.usage.count > $1.usage.count : $0.skill < $1.skill }
    }
}

/// One library skill with everything the skill list shows about it in columns.
public struct SkillOverview: Hashable, Sendable {
    public var id: String
    /// Projects whose choice includes it, plus this Mac when its choice does.
    public var places: Int
    /// Estimated tokens its name and description cost every session.
    public var tokens: Int
    public var lint: [LintFinding]
    public var audit: [AuditFinding]
}

extension SkillboxService {
    /// Places, cost, quality and audit for every library skill in one pass. Usage is left out: it
    /// reads gigabytes of session logs, so the caller asks for it separately and less often.
    public func skillOverviews() async throws -> [String: SkillOverview] {
        let config = try await store.configuration()
        let places = ([SelectionTarget.global] + config.resolvedProjects.map { SelectionTarget.project($0.id) })
            .map { config.storedSelection(for: $0).skillIDs }
        var result: [String: SkillOverview] = [:]
        for skill in try await store.catalog().skills {
            let directory = try await skillDirectory(skill.id)
            result[skill.id] = SkillOverview(
                id: skill.id,
                places: places.count { $0.contains(skill.id) },
                tokens: try await skillContextTokens(skill.id),
                lint: try SkillLint.check(skill: skill.id, directory: directory),
                audit: try SkillAudit.scan(skill: skill.id, directory: directory))
        }
        return result
    }
}
