import Foundation

extension LocalConfiguration {
    public var roots: [ProjectRoot] { projectRoots ?? [] }

    public func root(for project: Project) -> ProjectRoot? {
        guard let rootID = project.rootID else { return nil }
        return roots.first { $0.id == rootID }
    }

    /// The project as everything downstream must see it: its own record plus the attachments that
    /// apply to it. Since 0.47.0 there is no folder inheritance — every project owns its selection,
    /// and a parent folder is only a group in the window.
    ///
    /// This is the single seam where `selections.json` turns back into the shape the whole sync path
    /// reads. `Project.tools` and `.skillIDs` are never stored on the project — they are filled in here.
    public func resolved(_ project: Project) -> Project {
        var resolved = project
        let selection = storedSelection(for: .project(project.id))
        // Since 0.49.0 the clients are one Mac-wide setting, not a project's choice.
        resolved.tools = activeTools
        resolved.skillIDs = selection.skillIDs
        return resolved
    }

    public var resolvedProjects: [Project] { projects.map(resolved) }
}

extension SkillboxService {
    public func projectRoots() async throws -> [ProjectRoot] {
        try await store.configuration().roots.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Creates a parent folder together with the projects picked from it. Everything lands in one
    /// save, so a single user action takes a single recovery snapshot and never leaves a folder
    /// without its projects. The folder is only a group and a watch: each project gets its own copy
    /// of `selection` and of `manageGitignore`, and changing the folder's settings never touches it.
    @discardableResult
    public func addProjectRoot(_ root: ProjectRoot, folders: [String], selection: AttachmentSelection, manageGitignore: Bool? = nil, treatingExistingAsKnown: Bool = true) async throws -> ProjectRoot {
        var isDirectory: ObjCBool = false
        let rootURL = URL(fileURLWithPath: root.path).standardizedFileURL
        guard FileManager.default.fileExists(atPath: rootURL.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw SkillboxError.projectNotFound(root.path)
        }
        var config = try await store.configuration()
        guard !config.roots.contains(where: { $0.name.caseInsensitiveCompare(root.name) == .orderedSame }) else {
            throw SkillboxError.invalidInput("folder nadrzędny o nazwie \(root.name) już istnieje")
        }
        guard !config.roots.contains(where: { URL(fileURLWithPath: $0.path).standardizedFileURL.path == rootURL.path }) else {
            throw SkillboxError.invalidInput("folder \(rootURL.path) jest już dodany jako nadrzędny")
        }
        var stored = root
        stored.path = rootURL.path
        stored.ignoredPaths = Self.standardized(stored.ignoredPaths)
        var projects: [Project] = []
        var taken = Set(config.projects.map { $0.name.lowercased() })
        for folder in Self.standardized(folders) {
            guard FileManager.default.fileExists(atPath: folder, isDirectory: &isDirectory), isDirectory.boolValue else {
                throw SkillboxError.projectNotFound(folder)
            }
            guard !config.projects.contains(where: { URL(fileURLWithPath: $0.path).standardizedFileURL.path == folder }) else { continue }
            let name = Self.uniqueProjectName(URL(fileURLWithPath: folder).lastPathComponent, taken: taken)
            taken.insert(name.lowercased())
            projects.append(Project(name: name, path: folder, manageGitignore: manageGitignore, rootID: stored.id, overridesRoot: true))
        }
        if treatingExistingAsKnown {
            let projectPaths = (config.projects + projects).map { URL(fileURLWithPath: $0.path).standardizedFileURL.path }
            stored.ignoredPaths = Self.knownSubfolders(of: rootURL, besides: stored.ignoredPaths, excluding: projectPaths)
        }
        config.projectRoots = config.roots + [stored]
        config.projects.append(contentsOf: projects)
        let pruned = Self.pruned(selection)
        for project in projects { config.selections[project.id.uuidString] = pruned }
        try await store.save(config)
        return stored
    }

    /// Saves the folder's identity and watch settings. Its projects keep their own selections.
    public func updateProjectRoot(_ root: ProjectRoot) async throws {
        var config = try await store.configuration()
        guard let index = config.roots.firstIndex(where: { $0.id == root.id }) else {
            throw SkillboxError.projectNotFound(root.name)
        }
        guard !config.roots.contains(where: { $0.id != root.id && $0.name.caseInsensitiveCompare(root.name) == .orderedSame }) else {
            throw SkillboxError.invalidInput("folder nadrzędny o nazwie \(root.name) już istnieje")
        }
        var roots = config.roots
        var stored = root
        // The folder's location is set when it is added; editing only changes its name and watch.
        stored.path = roots[index].path
        stored.ignoredPaths = Self.standardized(stored.ignoredPaths)
        roots[index] = stored
        config.projectRoots = roots
        try await store.save(config)
    }

    /// Stops grouping and watching this folder. The projects stay exactly as they are — their own
    /// selections are untouched, because the folder never owned them.
    public func deleteProjectRoot(id: UUID) async throws {
        var config = try await store.configuration()
        guard config.roots.contains(where: { $0.id == id }) else { throw SkillboxError.projectNotFound(id.uuidString) }
        for index in config.projects.indices where config.projects[index].rootID == id {
            config.projects[index].rootID = nil
        }
        config.selections.removeValue(forKey: id.uuidString)
        config.projectRoots = config.roots.filter { $0.id != id }
        try await store.save(config)
    }

    /// Subfolders that appeared in a watched parent folder after it was added. A folder whose disk
    /// is not mounted is skipped rather than reported as an error: an unavailable folder must not
    /// break the projects list.
    public func scanProjectRoots() async throws -> [DetectedProjectFolder] {
        let config = try await store.configuration()
        let known = Set(config.projects.map { URL(fileURLWithPath: $0.path).standardizedFileURL.path })
        let fm = FileManager.default
        var found: [DetectedProjectFolder] = []
        for root in config.roots where root.watchesNewFolders {
            let url = URL(fileURLWithPath: root.path).standardizedFileURL
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else { continue }
            let ignored = Set(Self.standardized(root.ignoredPaths))
            let contents = (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
            for folder in contents {
                guard (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
                let path = folder.standardizedFileURL.path
                guard !known.contains(path), !ignored.contains(path) else { continue }
                found.append(DetectedProjectFolder(rootID: root.id, rootName: root.name, path: path))
            }
        }
        return found.sorted { $0.path.localizedCaseInsensitiveCompare($1.path) == .orderedAscending }
    }

    /// Adds detected subfolders as projects in one save. A new project starts with an empty choice —
    /// the folder is a group, not a template — but with the clients this Mac uses, so it can be
    /// synchronized right away.
    @discardableResult
    public func addDetectedFolders(_ folders: [DetectedProjectFolder]) async throws -> [Project] {
        guard !folders.isEmpty else { return [] }
        var config = try await store.configuration()
        let fm = FileManager.default
        var taken = Set(config.projects.map { $0.name.lowercased() })
        var added: [Project] = []
        for folder in folders {
            guard let root = config.roots.first(where: { $0.id == folder.rootID }) else {
                throw SkillboxError.projectNotFound(folder.rootName)
            }
            let path = URL(fileURLWithPath: folder.path).standardizedFileURL.path
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else {
                throw SkillboxError.projectNotFound(path)
            }
            guard !config.projects.contains(where: { URL(fileURLWithPath: $0.path).standardizedFileURL.path == path }) else { continue }
            let name = Self.uniqueProjectName(URL(fileURLWithPath: path).lastPathComponent, taken: taken)
            taken.insert(name.lowercased())
            let project = Project(name: name, path: path, rootID: root.id, overridesRoot: true)
            config.projects.append(project)
            config.selections[project.id.uuidString] = AttachmentSelection(tools: config.activeTools)
            added.append(project)
        }
        guard !added.isEmpty else { return [] }
        try await store.save(config)
        return added
    }

    /// Stops offering these subfolders. The paths are remembered on the parent folder, so a folder
    /// the user does not want as a project is not proposed again at every launch.
    public func ignoreDetectedFolders(_ folders: [DetectedProjectFolder]) async throws {
        guard !folders.isEmpty else { return }
        var config = try await store.configuration()
        var roots = config.roots
        for (index, root) in roots.enumerated() {
            let paths = Self.standardized(folders.filter { $0.rootID == root.id }.map(\.path))
            guard !paths.isEmpty else { continue }
            roots[index].ignoredPaths = Self.standardized(root.ignoredPaths + paths).sorted()
        }
        config.projectRoots = roots
        try await store.save(config)
    }

    /// Brings dismissed subfolders back into the scan.
    public func clearIgnoredFolders(rootID: UUID) async throws {
        var config = try await store.configuration()
        guard let index = config.roots.firstIndex(where: { $0.id == rootID }) else {
            throw SkillboxError.projectNotFound(rootID.uuidString)
        }
        var roots = config.roots
        roots[index].ignoredPaths = []
        config.projectRoots = roots
        try await store.save(config)
    }

    /// Every subfolder the parent folder holds right now, so only what appears later counts as new.
    ///
    /// Without this, "nowy podfolder" would mean "każdy, który nie jest projektem": a folder the
    /// user deliberately left unticked while adding the batch would be proposed again immediately,
    /// and a folder full of unrelated directories would open with a list of all of them. Bringing
    /// them back is one button — `Przywróć pominięte` in the folder's settings.
    /// Folders that became projects are left out: they are not skipped, and listing them would tell
    /// the user their folder skips a dozen subfolders when it skips none.
    static func knownSubfolders(of root: URL, besides existing: [String], excluding projects: [String]) -> [String] {
        let contents = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        let taken = Set(standardized(projects))
        let subfolders = contents
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .map { $0.standardizedFileURL.path }
            .filter { !taken.contains($0) }
        return standardized(existing + subfolders).sorted()
    }

    /// Normalizes a parent folder before it is stored, with the same rules a project follows.
    /// Project names must stay unique, and a subfolder discovered automatically cannot ask the user
    /// for a different one, so a taken name gets a numeric suffix instead of failing the whole scan.
    static func uniqueProjectName(_ base: String, taken: Set<String>) -> String {
        guard taken.contains(base.lowercased()) else { return base }
        var index = 2
        while taken.contains("\(base) \(index)".lowercased()) { index += 1 }
        return "\(base) \(index)"
    }

    static func standardized(_ paths: [String]) -> [String] {
        var seen = Set<String>()
        return paths.map { URL(fileURLWithPath: $0).standardizedFileURL.path }.filter { seen.insert($0).inserted }
    }
}
