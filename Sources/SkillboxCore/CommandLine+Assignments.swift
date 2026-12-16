import Foundation

extension AgentboxCommand {
    static func assign(_ args: [String], service: SkillboxService) async throws -> [String] {
        let invalid = UsageError(usage("assign"))
        guard args.count >= 3 else { throw invalid }
        let item: LibraryItemReference
        let name = args[1]
        switch args[0] {
        case "skill": item = .skill(name)
        case "doc": item = .document(name)
        case "plugin": item = .plugin(try await resolvePlugin(name, service: service).id)
        case "hook": item = .hook(try await resolveHook(name, service: service).id)
        case "mcp":
            guard let server = try await service.mcpConfiguration().servers.first(where: { $0.name == name }) else {
                throw SkillboxError.mcpConflict("serwer MCP nie istnieje: \(name)")
            }
            item = .server(server.id)
        default: throw invalid
        }
        var adding = Set<SelectionTarget>(), removing = Set<SelectionTarget>()
        var replace = false
        var options = args.dropFirst(2)
        while let option = options.popFirst() {
            if option == "--replace" { replace = true; continue }
            let pair = option.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard let value = pair.count == 2 ? String(pair[1]) : options.popFirst(), !value.isEmpty, !value.hasPrefix("--") else { throw invalid }
            switch pair.first {
            case "--global":
                if value == "on" { adding.insert(.global) }
                else if value == "off" { removing.insert(.global) }
                else { throw invalid }
            case "--add", "--remove":
                for project in value.components(separatedBy: ",") {
                    let target = SelectionTarget.project(try await resolve(project, service: service).id)
                    if pair.first == "--add" { adding.insert(target) } else { removing.insert(target) }
                }
            default: throw invalid
            }
        }
        guard !adding.isEmpty || !removing.isEmpty else { throw invalid }
        try await service.assign(item, adding: adding, removing: removing, replacingDocuments: replace)
        return ["Zapisano przypisania: \(name). Zsynchronizuj zmienione miejsca."]
    }
}
