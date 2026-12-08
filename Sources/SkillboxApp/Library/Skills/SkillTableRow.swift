import SkillboxCore

/// One line of the skills table: a repository group or a skill inside it. The sortable values are
/// plain properties, so a column can sort by them; a group sorts by its name only.
struct SkillTableRow: Identifiable {
    let group: SkillGroup
    let skill: Skill?
    var name = ""
    var places = 0
    var uses = 0
    var tokens = 0
    /// Lint and audit findings together — how much there is to look at.
    var issues = 0
    var id: String { skill?.id ?? group.id }

    init(group: SkillGroup) { self.group = group; self.skill = nil; self.name = group.name }
    init(skill: Skill, in group: SkillGroup, overview: SkillOverview?, usage: SkillUsage?) {
        self.group = group; self.skill = skill; self.name = skill.name
        places = overview?.places ?? 0
        tokens = overview?.tokens ?? 0
        issues = (overview?.lint.count ?? 0) + (overview?.audit.count ?? 0)
        uses = usage?.count ?? 0
    }
}
