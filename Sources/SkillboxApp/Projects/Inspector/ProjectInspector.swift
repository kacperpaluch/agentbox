import SwiftUI
import SkillboxCore

/// One project, in one place. It used to take four sheets — the configuration report, the editor,
/// Claude plugins and the folder switch inside the editor — each opened from the row's menu. Now
/// selecting the row answers what the project gets, lets the choice be changed next to that answer,
/// and keeps synchronization one click away, behind the same preview as before.
struct ProjectInspector: View {
    let model: AppModel
    let project: Project
    @AppStorage("AgentboxInspectorTab") private var tab: InspectorTab = .overview
    @State private var syncing = false
    @State private var adopting = false

    private var state: ProjectStatus.State? { model.statuses[project.id]?.state }
    private var usesClaude: Bool { model.enabledTools.contains(.claude) && project.tools.contains(.claude) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(Space.page)
            Divider()
            Picker("Widok", selection: $tab) { ForEach(InspectorTab.allCases) { Text($0.rawValue).tag($0) } }
                .pickerStyle(.segmented).labelsHidden()
                .padding(.horizontal, Space.page).padding(.vertical, Space.row)
            Divider()
            switch tab {
            case .overview:
                scrolling {
                    ProjectOverviewSection(model: model, project: project) { adopting = true }
                    if usesClaude { ClaudeInstalledPluginsSection(model: model, project: project) }
                }
            // Scrolls itself, so its save bar can stay pinned below the form.
            case .attachments: ProjectAttachmentsSection(model: model, project: project)
            }
        }
        .sheet(isPresented: $syncing) { MCPPreviewView(model: model, project: project) }
        .sheet(isPresented: $adopting) { AdoptSkillsView(model: model, project: project) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.row) {
            HStack(alignment: .firstTextBaseline) {
                Text(project.name).font(.title3.bold()).lineLimit(1)
                Spacer()
                Menu("Więcej akcji", systemImage: "ellipsis.circle") {
                    Button("Przejmij z projektu…") { adopting = true }
                }
                .labelStyle(.iconOnly).menuStyle(.borderlessButton).fixedSize()
                if isPending {
                    Button("Synchronizuj…") { syncing = true }.buttonStyle(.borderedProminent).disabled(model.isWorking)
                } else {
                    Button("Synchronizuj…") { syncing = true }.disabled(model.isWorking || state == .missing)
                }
            }
            Text(project.path).rowMetadata().lineLimit(1).truncationMode(.middle).textSelection(.enabled).help(project.path)
            ProjectStatusBadge(state: state)
            if case .blocked(let reason)? = state { Text(reason).font(.caption).foregroundStyle(.red).textSelection(.enabled) }
        }
    }

    private func scrolling(@ViewBuilder _ content: () -> some View) -> some View {
        ScrollView { VStack(alignment: .leading, spacing: 0) { content() }.padding(Space.page).frame(maxWidth: .infinity, alignment: .leading) }
    }

    private var isPending: Bool { if case .pending? = state { true } else { false } }
}
