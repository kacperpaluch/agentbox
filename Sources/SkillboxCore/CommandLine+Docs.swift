import Foundation

extension AgentboxCommand {
    static func docs(_ rest: [String], service: SkillboxService, args: [String]) async throws -> [String] {
        guard let action = rest.first else { throw UsageError(docsUsage) }
        switch action {
        case "list":
            let config = try await service.docsConfiguration()
            if wantsJSON(args) { return try json(config.docs.sorted { $0.name < $1.name }) }
            return config.docs.sorted { $0.name < $1.name }.map { "\($0.id)\t\($0.tags.joined(separator: ","))\t\($0.content.count) znaków" }
        // The text alone, ready for `docs edit --file -`. Printing a line ends it with a newline, so
        // the document's own last one is left out and a round trip changes nothing.
        case "show" where rest.count >= 2:
            guard let doc = try await service.docsConfiguration().docs.first(where: { $0.id == rest[1] }) else { throw SkillboxError.docNotFound(rest[1]) }
            return [doc.content.hasSuffix("\n") ? String(doc.content.dropLast()) : doc.content]
        case "new" where rest.count >= 2:
            let content = try option("--file", in: args).map(readText) ?? ""
            let doc = try await service.createDoc(id: rest[1], name: option("--name", in: args) ?? "", tags: csv("--tags", in: args), content: content)
            return ["Utworzono dokument \(doc.id)"]
        case "edit" where rest.count >= 2:
            guard let doc = try await service.docsConfiguration().docs.first(where: { $0.id == rest[1] }) else { throw SkillboxError.docNotFound(rest[1]) }
            let file = option("--file", in: args), name = option("--name", in: args)
            guard file != nil || name != nil else { throw UsageError(docsUsage) }
            try await service.saveDocContent(docID: doc.id, name: name ?? doc.name, content: try file.map(readText) ?? doc.content)
            return ["Zapisano dokument \(doc.id)"]
        case "usage" where rest.count >= 2:
            let report = try await service.usage(ofDoc: rest[1])
            guard let summary = report.summary else { return ["Dokument \(rest[1]) nie jest przypisany do niczego"] }
            return ["Dokument \(rest[1]) — używany przez: \(summary)"] + report.projects.map { "  \($0)" }
        case "tag" where rest.count >= 3:
            try await service.setDocTags(docID: rest[1], tags: Array(rest.dropFirst(2)))
            return ["Zapisano tagi"]
        case "delete" where rest.count >= 2:
            let ids = Array(rest.dropFirst())
            try await service.deleteDocs(ids: ids)
            return ["Usunięto \(PolishNoun.document(ids.count)): \(ids.joined(separator: ", "))"]
        case "preview" where rest.count >= 2:
            let project = try await resolve(rest[1], service: service)
            return try await service.previewDocs(projectID: project.id).flatMap { preview -> [String] in
                if preview.leaveAsIs { return ["--- \(preview.file)", "(plik nie jest zarządzany przez Agentbox i nie da się go odczytać jako tekst — zostanie bez zmian)"] }
                return ["--- \(preview.file)", preview.content.isEmpty ? "(plik nie zostanie utworzony)" : preview.content]
            }
        case "sync" where rest.count >= 2:
            let project = try await resolve(rest[1], service: service)
            _ = try await service.syncDocs(projectID: project.id)
            return ["Zsynchronizowano dokumenty"]
        default: throw UsageError(docsUsage)
        }
    }

}
