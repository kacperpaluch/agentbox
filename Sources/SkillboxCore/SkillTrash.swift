import Foundation

/// A skill removed from the library, kept with its catalog record so it comes back exactly as it was.
public struct TrashedSkill: Codable, Identifiable, Hashable, Sendable {
    public var skill: Skill
    public var deletedAt: Date
    /// `<batch>/<skill id>` inside `.agentbox-trash`; names one deletion of one skill.
    public var entry: String
    /// Set when the record cannot be read; the entry is listed instead of silently skipped.
    public var problem: String?
    public var id: String { entry }

    enum CodingKeys: String, CodingKey { case skill, deletedAt }
    public init(skill: Skill, deletedAt: Date, entry: String = "", problem: String? = nil) {
        self.skill = skill; self.deletedAt = deletedAt; self.entry = entry; self.problem = problem
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        skill = try c.decode(Skill.self, forKey: .skill); deletedAt = try c.decode(Date.self, forKey: .deletedAt); entry = ""
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(skill, forKey: .skill); try c.encode(deletedAt, forKey: .deletedAt)
    }
}

extension SkillboxService {
    /// How long a deleted skill can be restored. Matches skillshare's trash.
    public static let trashRetentionDays = 7

    var trashDirectory: URL { store.root.appending(path: ".agentbox-trash") }

    static func trashEncoder() -> JSONEncoder {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    /// A new batch folder for one deletion. Created 0700: a skill can carry scripts and notes.
    func newTrashBatch() throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: trashDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let stamp = ISO8601DateFormatter().string(from: .now).replacingOccurrences(of: ":", with: "-")
        let batch = trashDirectory.appending(path: "\(stamp)-\(UUID().uuidString.prefix(6))")
        try fm.createDirectory(at: batch, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return batch
    }

    /// Writes the record and returns where the skill folder has to be moved.
    func trashEntry(for skill: Skill, in batch: URL) throws -> URL {
        let entry = batch.appending(path: skill.id)
        try FileManager.default.createDirectory(at: entry, withIntermediateDirectories: true)
        try Self.trashEncoder().encode(TrashedSkill(skill: skill, deletedAt: .now)).write(to: entry.appending(path: "entry.json"), options: .atomic)
        return entry.appending(path: "files")
    }

    /// Every deleted skill still in the trash, newest first. Expired ones are removed first.
    public func trashedSkills() async throws -> [TrashedSkill] {
        try purgeExpiredTrash()
        let fm = FileManager.default
        guard fm.fileExists(atPath: trashDirectory.path) else { return [] }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        var result: [TrashedSkill] = []
        for batch in try fm.contentsOfDirectory(at: trashDirectory, includingPropertiesForKeys: nil) where batch.hasDirectoryPath {
            for entry in try fm.contentsOfDirectory(at: batch, includingPropertiesForKeys: nil) where entry.hasDirectoryPath {
                let name = "\(batch.lastPathComponent)/\(entry.lastPathComponent)"
                do {
                    var item = try decoder.decode(TrashedSkill.self, from: Data(contentsOf: entry.appending(path: "entry.json")))
                    item.entry = name
                    result.append(item)
                } catch {
                    let placeholder = Skill(id: entry.lastPathComponent, name: entry.lastPathComponent, source: SkillSource(kind: .local, location: ""))
                    result.append(TrashedSkill(skill: placeholder, deletedAt: .distantPast, entry: name, problem: "nie da się odczytać entry.json: \(error.localizedDescription)"))
                }
            }
        }
        return result.sorted { $0.deletedAt > $1.deletedAt }
    }

    /// Puts a skill back into the library: its folder, name, tags and source. Project assignments
    /// are not restored — they were removed on purpose and the projects may have moved on.
    /// `name` is a skill id (its newest deletion) or an exact `<batch>/<id>` entry.
    @discardableResult
    public func restoreTrashedSkill(_ name: String) async throws -> Skill {
        let candidates = try await trashedSkills().filter { $0.problem == nil && ($0.entry == name || $0.skill.id == name) }
        guard let item = candidates.first else { throw SkillboxError.skillNotFound("\(name) w koszu") }
        var catalog = try await store.catalog()
        guard !catalog.skills.contains(where: { $0.id == item.skill.id }) else {
            throw SkillboxError.invalidInput("skill \(item.skill.id) już jest w bibliotece — usuń go albo zmień mu nazwę, zanim przywrócisz kopię z kosza")
        }
        let target = try await skillDirectory(item.skill.id)
        let fm = FileManager.default
        guard !fm.fileExists(atPath: target.path) else { throw SkillboxError.unsafePath("folder \(target.path) już istnieje") }
        let entry = trashDirectory.appending(path: item.entry)
        let files = entry.appending(path: "files")
        guard fm.fileExists(atPath: files.path) else { throw SkillboxError.skillNotFound("pliki \(item.skill.id) w koszu") }
        try fm.moveItem(at: files, to: target)
        catalog.skills.append(item.skill)
        do {
            try await store.save(catalog)
        } catch {
            var report = RollbackReport()
            report.attempt(item.skill.id) { try fm.moveItem(at: target, to: files) }
            throw report.error(after: error, keeping: report.succeeded ? nil : target.path)
        }
        try fm.removeItem(at: entry)
        let batch = entry.deletingLastPathComponent()
        if (try fm.contentsOfDirectory(atPath: batch.path)).isEmpty { try fm.removeItem(at: batch) }
        return item.skill
    }

    /// Removes everything in the trash for good. Returns how many skills went.
    @discardableResult
    public func emptyTrash() async throws -> Int {
        let count = try await trashedSkills().count
        if FileManager.default.fileExists(atPath: trashDirectory.path) { try FileManager.default.removeItem(at: trashDirectory) }
        return count
    }

    /// Batches older than the retention period. The batch folder's own date is the deletion time.
    func purgeExpiredTrash(now: Date = .now) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: trashDirectory.path) else { return }
        let limit = now.addingTimeInterval(-Double(Self.trashRetentionDays) * 86_400)
        for batch in try fm.contentsOfDirectory(at: trashDirectory, includingPropertiesForKeys: [.creationDateKey]) {
            let created = try batch.resourceValues(forKeys: [.creationDateKey]).creationDate ?? now
            if created < limit { try fm.removeItem(at: batch) }
        }
    }
}
