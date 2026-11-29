import SwiftUI
import SkillboxCore

/// What the Projekty list shows. "Problemy" are the projects that cannot be synchronized as they are.
enum ProjectFilter: String, CaseIterable, Identifiable {
    case all = "Wszystkie", pending = "Do synchronizacji", problems = "Problemy"
    var id: String { rawValue }

    func includes(_ state: ProjectStatus.State?) -> Bool {
        switch (self, state) {
        case (.all, _), (.pending, .pending?), (.problems, .blocked?), (.problems, .missing?): true
        default: false
        }
    }
    /// Lower comes first: what needs a decision, then what needs a sync, then everything else.
    static func rank(_ state: ProjectStatus.State?) -> Int {
        switch state {
        case .blocked?: 0
        case .missing?: 1
        case .pending?: 2
        case .synced?: 3
        case nil: 4
        }
    }
    static func matches(_ project: Project, search: String) -> Bool {
        search.isEmpty || project.name.localizedStandardContains(search) || project.path.localizedStandardContains(search)
    }
    static func sorted(_ projects: [Project], statuses: [UUID: ProjectStatus]) -> [Project] {
        projects.sorted {
            let (left, right) = (rank(statuses[$0.id]?.state), rank(statuses[$1.id]?.state))
            return left != right ? left < right : $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }
}
