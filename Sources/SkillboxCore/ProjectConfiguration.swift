import Foundation

public enum LibraryItemReference: Hashable, Sendable {
    case skill(String), server(UUID), document(String), plugin(UUID), hook(UUID)
}

public struct ProjectConfigurationItem: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let kind: String
    public let reason: String
    public let state: String
    public let paths: [String]
    public let reference: LibraryItemReference?
    public let changes: [SkillFileChange]
}

public struct ProjectConfigurationReport: Sendable {
    public let project: Project
    public let items: [ProjectConfigurationItem]
    public let globalSkills: [String]
    public let problems: [String]
}

extension SkillboxService {
    /// Explains the same effective selection used by synchronization, without changing the project.
    public func projectConfiguration(projectID: UUID) async throws -> ProjectConfigurationReport {
        let config = try await store.configuration()
        guard let project = config.resolvedProjects.first(where: { $0.id == projectID }) else { throw SkillboxError.projectNotFound(projectID.uuidString) }
        let selection = config.storedSelection(for: .project(projectID))
        let source = "Projekt „\(project.name)”"
        let catalog = try await store.catalog(), mcp = try await store.mcpConfiguration(), docs = try await store.docsConfiguration()
        var problems: [String] = [], items: [ProjectConfigurationItem] = []
        var preview: ProjectSyncPreview?
        do {
            preview = try await previewProjectSync(projectID: projectID)
            if let problem = preview?.editsProblem { problems.append(problem) }
        }
        catch { problems.append(error.localizedDescription) }
        func reason(_ chosen: Bool) -> String? { chosen ? source + " → wybór bezpośredni" : nil }
        let selected = Set(Self.selectedSkills(in: catalog, for: project).map(\.id))
        var drifted = Set<String>()
        if preview != nil {
            do { drifted = Set(try await driftedSkills(projectID: projectID).map(\.path)) }
            catch { problems.append(error.localizedDescription) }
        }
        var targets: [SkillTarget] = []
        do { targets = try Self.skillTargets(project: URL(fileURLWithPath: project.path), tools: project.tools).filter { !$0.isLegacy } }
        catch { problems.append(error.localizedDescription) }
        for skill in catalog.skills.sorted(by: { $0.name < $1.name }) {
            guard let why = reason(selection.skillIDs.contains(skill.id)) else { continue }
            guard selected.contains(skill.id) else { continue }
            for target in targets {
                let path = target.url.appending(path: skill.id)
                var state = "Zablokowany — zobacz problem powyżej", changes: [SkillFileChange] = []
                if let plan = preview?.skills.first(where: { $0.target == target.url.path }) {
                    do {
                        guard Self.isSafeSkillID(skill.id) else { throw SkillboxError.unsafePath(skill.id) }
                        let desired = try SkillTree.read(try await skillDirectory(skill.id))
                        let exists = FileManager.default.fileExists(atPath: path.path)
                        let current = exists ? try SkillTree.read(path) : SkillTree(entries: [:])
                        changes = current.changes(to: desired)
                        if plan.added.contains(skill.id) { state = "Do dodania" }
                        else if drifted.contains(path.path) || plan.edited.contains(skill.id) { state = "Zmiana w projekcie" }
                        else { state = changes.isEmpty ? "Aktualny" : "Do aktualizacji" }
                    } catch { state = "Nie można porównać"; problems.append(error.localizedDescription) }
                }
                items.append(ProjectConfigurationItem(id: "skill/\(path.path)", name: skill.name, kind: "Skill · \(target.tools.map(\.rawValue).joined(separator: ", "))", reason: why, state: state, paths: [path.path], reference: .skill(skill.id), changes: changes))
            }
        }
        // MCP state describes its shared file, not a claim that a particular server changed.
        for server in mcp.servers.sorted(by: { $0.name < $1.name }) {
            guard let why = reason(selection.serverIDs.contains(server.id)) else { continue }
            let plans = preview?.mcp.filter { project.tools.contains($0.tool) } ?? []
            let state: String
            if !server.enabled { state = "Wyłączony w bibliotece" }
            else if preview == nil { state = "Zablokowany — zobacz problem powyżej" }
            else if plans.contains(where: { $0.edited.contains(server.name) }) { state = "Zmiana w projekcie" }
            else if plans.contains(where: { $0.added.contains(server.name) }) { state = "Do dodania" }
            else { state = plans.allSatisfy { Self.fileMatches($0.file, content: $0.content) } ? "Aktualny" : "Plik MCP wymaga synchronizacji" }
            items.append(ProjectConfigurationItem(id: "mcp/\(server.id)", name: server.name, kind: "MCP", reason: why, state: state, paths: plans.map(\.file), reference: .server(server.id), changes: []))
        }
        for doc in docs.docs.sorted(by: { $0.name < $1.name }) {
            guard let why = reason(selection.docIDs.contains(doc.id)) else { continue }
            let plans = preview?.docs ?? []
            let state = preview == nil ? "Zablokowany — zobacz problem powyżej" : plans.allSatisfy { Self.fileMatches($0.file, content: $0.content) } ? "Aktualny" : "Do synchronizacji"
            items.append(ProjectConfigurationItem(id: "doc/\(doc.id)", name: doc.name, kind: "Dokument", reason: why, state: state, paths: plans.map(\.file), reference: .document(doc.id), changes: []))
        }
        for plugin in catalog.claudePlugins ?? [] where (selection.claudePluginIDs ?? []).contains(plugin.id) {
            let status = preview?.plugins.first { $0.id == plugin.id }
            let pluginState = status.map { $0.isInstalled ? "Zapisany w ustawieniach Claude" : "Do instalacji" } ?? "Nie można sprawdzić"
            items.append(ProjectConfigurationItem(id: "plugin/\(plugin.id)", name: plugin.name, kind: "Plugin Claude", reason: source + " → wybór bezpośredni", state: pluginState,
                                                  paths: [URL(fileURLWithPath: project.path).appending(path: plugin.scope.settingsPath).path], reference: .plugin(plugin.id), changes: []))
        }
        for hook in (catalog.hooks ?? []).sorted(by: { $0.name < $1.name }) where (selection.hookIDs ?? []).contains(hook.id) {
            let plans = preview?.hooks.filter { hook.tools.contains($0.tool) } ?? []
            let state: String
            if preview == nil { state = "Zablokowany — zobacz problem powyżej" }
            else if plans.isEmpty { state = "Projekt nie używa Claude Code ani Codex" }
            else if plans.contains(where: { $0.edited.contains(hook.name) }) { state = "Zmiana w projekcie" }
            else if plans.contains(where: { $0.added.contains(hook.name) }) { state = "Do dodania" }
            else if plans.contains(where: { $0.updated.contains(hook.name) }) { state = "Do aktualizacji" }
            else { state = plans.contains(where: \.changed) ? "Plik hooków wymaga synchronizacji" : "Aktualny" }
            items.append(ProjectConfigurationItem(id: "hook/\(hook.id)", name: hook.name, kind: "Hook · \(hook.event)", reason: source + " → wybór bezpośredni", state: state,
                                                  paths: plans.map(\.file), reference: .hook(hook.id), changes: []))
        }
        if let preview {
            for plan in preview.hooks {
                for name in plan.removed {
                    items.append(ProjectConfigurationItem(id: "remove-hook/\(plan.tool)/\(name)", name: name, kind: "Hook · \(plan.tool.rawValue)", reason: "Poprzedni zapis Agentbox; brak w obecnym wyborze", state: "Do usunięcia", paths: [plan.file], reference: nil, changes: []))
                }
            }
            for plan in preview.skills {
                for id in plan.removed {
                    items.append(ProjectConfigurationItem(id: "remove/\(plan.target)/\(id)", name: id, kind: "Skill · \(plan.label)", reason: "Poprzedni manifest Agentbox; brak w obecnym wyborze tego klienta", state: "Do usunięcia", paths: [URL(fileURLWithPath: plan.target).appending(path: id).path], reference: catalog.skills.contains { $0.id == id } ? .skill(id) : nil, changes: []))
                }
            }
            for plan in preview.mcp {
                for name in plan.removed {
                    items.append(ProjectConfigurationItem(id: "remove-mcp/\(plan.tool)/\(name)", name: name, kind: "MCP · \(plan.tool.rawValue)", reason: "Poprzedni manifest Agentbox; brak w obecnym wyborze tego klienta", state: "Do usunięcia", paths: [plan.file], reference: nil, changes: []))
                }
            }
            for plan in preview.docs where !plan.removed.isEmpty {
                items.append(ProjectConfigurationItem(id: "remove-doc/\(plan.file)", name: plan.removed.joined(separator: ", "), kind: "Dokument", reason: "Poprzedni manifest Agentbox", state: "Do usunięcia lub zastąpienia", paths: [plan.file], reference: nil, changes: []))
            }
        }
        let global = config.storedSelection(for: .global)
        let globalSkills = try await selectedSkills(ids: global.skillIDs)
        return ProjectConfigurationReport(project: project, items: items, globalSkills: globalSkills.map { "\($0.name) · \(global.tools.map(\.rawValue).joined(separator: ", "))" }, problems: Array(Set(problems)).sorted())
    }
}
