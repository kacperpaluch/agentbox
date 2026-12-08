import SwiftUI
import SkillboxCore

/// The skill's own column: where it comes from, its name and tags on one line.
struct SkillNameCell: View {
    let skill: Skill
    /// Shown only by a search that found this skill through its `SKILL.md`, not its name.
    var matchedInContent = false
    var body: some View {
        HStack(spacing: Space.row) {
            Image(systemName: skill.source.kind == .git ? "network" : "internaldrive").foregroundStyle(.tint)
            Text(skill.name).lineLimit(1)
            ForEach(skill.tags.prefix(3), id: \.self) { Text("#\($0)").font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            if matchedInContent { MetaBadge(text: "w treści", tint: .secondary) }
        }
    }
}

/// What needs attention about a skill, most urgent first: a pending update, audit findings,
/// quality remarks, a source that is gone. Nothing at all when the skill is fine.
struct SkillStateCell: View {
    let skill: Skill
    let updateAvailable: Bool
    let overview: SkillOverview?
    let skillsDirectory: URL
    var body: some View {
        HStack(spacing: Space.tight) {
            if updateAvailable { MetaBadge(text: "Aktualizacja", tint: .orange) }
            if let audit = overview?.audit, !audit.isEmpty {
                MetaBadge(text: "Audyt \(audit.count)", tint: audit.contains { $0.severity == .critical } ? .red : .orange)
                    .help(audit.prefix(6).map { "\($0.file):\($0.line) \($0.rule)" }.joined(separator: "\n"))
            }
            if let lint = overview?.lint, !lint.isEmpty {
                MetaBadge(text: "Uwagi \(lint.count)", tint: lint.contains { $0.severity == .error } ? .orange : .secondary)
                    .help(lint.map(\.message).joined(separator: "\n"))
            }
            if skill.source.localState(skillsDirectory: skillsDirectory) == .missing {
                MetaBadge(text: "Brak źródła", tint: .secondary).help("Folder, z którego dodano skill, nie istnieje: \(skill.source.location)")
            }
        }
    }
}
