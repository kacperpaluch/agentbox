import Foundation

/// How often a skill was invoked, read from Claude Code's session logs.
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
    public var tokens: Int { skills.reduce(0) { $0 + $1.tokens } }
    public var unused: [String] { skills.filter { $0.usage.count == 0 }.map(\.skill) }

    enum CodingKeys: String, CodingKey { case place, path, skills, tokens, unused }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(place, forKey: .place); try c.encodeIfPresent(path, forKey: .path); try c.encode(skills, forKey: .skills)
        try c.encode(tokens, forKey: .tokens); try c.encode(unused, forKey: .unused)
    }
    public init(place: String, path: String?, skills: [Item]) { self.place = place; self.path = path; self.skills = skills }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        place = try c.decode(String.self, forKey: .place); path = try c.decodeIfPresent(String.self, forKey: .path); skills = try c.decode([Item].self, forKey: .skills)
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
        let events = try SkillUsageLog.events(home: home, days: days)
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
        var places = [PlaceAnalysis(place: "Ten Mac", path: nil, skills: try await items(config.storedSelection(for: .global).skillIDs, path: nil))]
        for project in config.resolvedProjects.sorted(by: { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) {
            places.append(PlaceAnalysis(place: project.name, path: project.path, skills: try await items(config.storedSelection(for: .project(project.id)).skillIDs, path: project.path)))
        }
        return places
    }

    /// Library skills with their use across all sessions — the ones nobody calls are candidates to drop.
    public func skillUsage(home: URL = FileManager.default.homeDirectoryForCurrentUser, days: Int = 30) async throws -> [(skill: String, usage: SkillUsage)] {
        let events = try SkillUsageLog.events(home: home, days: days)
        return try await store.catalog().skills.map { skill in
            let hits = events.filter { SkillUsageLog.matches($0.skill, skill.id) }
            return (skill.id, SkillUsage(count: hits.count, lastUsed: hits.map(\.date).max()))
        }.sorted { $0.usage.count != $1.usage.count ? $0.usage.count > $1.usage.count : $0.skill < $1.skill }
    }
}
