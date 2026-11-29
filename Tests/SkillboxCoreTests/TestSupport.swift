import Foundation
@testable import SkillboxCore

/// Test-only conveniences that take a project or folder with its attachments still written on it,
/// the way the API looked before selections moved into `selections.json`.
///
/// They exist so the suites can keep saying `Project(name:path:tools:skillIDs:)` — which reads well
/// in a test — without the production API carrying a second way to pass the same thing. Each one
/// splits the value into the record and its selection and calls the real method.
extension SkillboxService {
    /// The identity half of a project: everything `projects.local.json` still stores.
    private static func record(_ project: Project) -> Project {
        Project(id: project.id, name: project.name, path: project.path,
                manageGitignore: project.manageGitignore, rootID: project.rootID, overridesRoot: project.overridesRoot)
    }

    /// Omitting the server or document arguments means "leave them as they are" — the way the old
    /// API behaved, where they lived in files this call did not touch.
    private func merged(_ project: Project, _ existing: AttachmentSelection, serverIDs: [UUID]?, serverTags: [String]?, docIDs: [String]?, docTags: [String]?) -> AttachmentSelection {
        AttachmentSelection(tools: project.tools, skillIDs: project.skillIDs, skillTags: project.tags,
                            excludedSkillIDs: project.excludedSkillIDs ?? [],
                            serverIDs: serverIDs ?? existing.serverIDs, serverTags: serverTags ?? existing.serverTags,
                            docIDs: docIDs ?? existing.docIDs, docTags: docTags ?? existing.docTags)
    }

    private func merged(_ root: ProjectRoot, _ existing: AttachmentSelection, serverIDs: [UUID]?, serverTags: [String]?, docIDs: [String]?, docTags: [String]?) -> AttachmentSelection {
        AttachmentSelection(tools: root.tools, skillIDs: root.skillIDs, skillTags: root.tags,
                            excludedSkillIDs: root.excludedSkillIDs ?? [],
                            serverIDs: serverIDs ?? existing.serverIDs, serverTags: serverTags ?? existing.serverTags,
                            docIDs: docIDs ?? existing.docIDs, docTags: docTags ?? existing.docTags)
    }

    @discardableResult
    func addProject(_ project: Project, serverIDs: [UUID]? = nil, serverTags: [String]? = nil, docIDs: [String]? = nil, docTags: [String]? = nil) async throws -> Project {
        let existing = try await store.configuration().storedSelection(for: .project(project.id))
        return try await addProject(Self.record(project), selection: merged(project, existing, serverIDs: serverIDs, serverTags: serverTags, docIDs: docIDs, docTags: docTags))
    }

    func updateProject(_ project: Project, serverIDs: [UUID]? = nil, serverTags: [String]? = nil, docIDs: [String]? = nil, docTags: [String]? = nil) async throws {
        let existing = try await store.configuration().storedSelection(for: .project(project.id))
        try await updateProject(Self.record(project), selection: merged(project, existing, serverIDs: serverIDs, serverTags: serverTags, docIDs: docIDs, docTags: docTags))
    }

    @discardableResult
    func addProjectRoot(_ root: ProjectRoot, folders: [String], serverIDs: [UUID]? = nil, serverTags: [String]? = nil, docIDs: [String]? = nil, docTags: [String]? = nil, treatingExistingAsKnown: Bool = true) async throws -> ProjectRoot {
        return try await addProjectRoot(root, folders: folders,
                                        selection: merged(root, AttachmentSelection(), serverIDs: serverIDs, serverTags: serverTags, docIDs: docIDs, docTags: docTags),
                                        treatingExistingAsKnown: treatingExistingAsKnown)
    }

    /// What a place has attached, as the assertions used to read it straight out of `mcp.json` and
    /// `docs.json`.
    func storedSelection(id: UUID) async throws -> AttachmentSelection {
        try await store.configuration().storedSelection(for: .project(id))
    }

    // Shorthands over the calls the CLI and the app make, so a test reads as one step.

    /// The pre-0.48 test shape: a tag in a test stands for the items carrying it, which is exactly
    /// what the migration did to a real library.
    func configureProject(id: UUID, skillIDs: [String], tags: [String]) async throws {
        guard let project = try await storedProjects().first(where: { $0.id == id }) else { throw SkillboxError.projectNotFound(id.uuidString) }
        var selection = try await selection(for: .project(project.id))
        let wanted = Set(tags.map { $0.lowercased() })
        let tagged = try await listSkills().filter { !wanted.isDisjoint(with: $0.tags.map { $0.lowercased() }) }.map(\.id)
        selection.skillIDs = Array(Set(skillIDs).union(tagged)).sorted()
        try await setSelection(selection, for: .project(project.id))
    }

    func configureProject(name: String, skillIDs: [String], tags: [String]) async throws {
        guard let project = try await storedProjects().first(where: { $0.name == name }) else { throw SkillboxError.projectNotFound(name) }
        try await configureProject(id: project.id, skillIDs: skillIDs, tags: tags)
    }

    func setMCPServers(projectID: UUID, serverIDs: [UUID], tags: [String]) async throws {
        let wanted = Set(tags.map { $0.lowercased() })
        let tagged = try await mcpConfiguration().servers.filter { !wanted.isDisjoint(with: ($0.tags ?? []).map { $0.lowercased() }) }.map(\.id)
        try await setMCPServers(projectID: projectID, serverIDs: Array(Set(serverIDs).union(tagged)))
    }

    func setDocs(projectID: UUID, docIDs: [String], tags: [String]) async throws {
        let wanted = Set(tags.map { $0.lowercased() })
        let tagged = try await docsConfiguration().docs.filter { !wanted.isDisjoint(with: $0.tags.map { $0.lowercased() }) }.map(\.id)
        try await setDocs(projectID: projectID, docIDs: Array(Set(docIDs).union(tagged)))
    }

    func syncProject(name: String) async throws -> [Tool: SyncResult] {
        guard let project = try await listProjects().first(where: { $0.name == name }) else { throw SkillboxError.projectNotFound(name) }
        return try await syncProject(id: project.id)
    }

    /// What `agentbox update <skill>` does: preview, then apply exactly what was previewed.
    @discardableResult
    func updateSkills(ids: [String]) async throws -> SkillUpdateResult {
        let plan = try await previewSkillUpdates(ids: ids)
        return SkillUpdateResult(updated: try await applySkillUpdates(plan.updates), failed: plan.failed, unchanged: plan.unchanged)
    }
}
