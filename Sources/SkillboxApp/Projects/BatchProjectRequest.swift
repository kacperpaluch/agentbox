import SwiftUI
import SkillboxCore

/// What `Dodaj wiele` produces: a parent folder plus the subfolders picked from it.
struct BatchProjectRequest {
    var root: ProjectRoot
    var folders: [String] = []
    var selection = AttachmentSelection()
    /// The `.gitignore` choice of the form, copied to every project it adds.
    var manageGitignore: Bool?
    /// Subfolders left unticked are an answer too, so by default they are not proposed again.
    var treatingExistingAsKnown = true
}
