import SwiftUI
import SkillboxCore
import Sparkle

struct ContentView: View {
    @State private var model: AppModel
    let updater: SPUUpdater
    @State private var showGit = false
    @State private var showProject = false
    init(updater: SPUUpdater) { self.updater = updater; _model = State(initialValue: AppModel()) }
    var body: some View {
        NavigationSplitView { VStack(spacing: 0) { List(SectionKind.allCases, selection: $model.section) { item in
            // The detected-folders banner lives in the Projects tab, so without this the question
            // would wait unseen for whoever happens to open that tab.
            HStack {
                Label(item.rawValue, systemImage: item.icon)
                Spacer()
                // Updates found by the last check (also the automatic one) and skills new in their repositories.
                if item == .library, model.updateAvailable.count + model.upstreamPending.count > 0 {
                    Text(model.updateAvailable.count + model.upstreamPending.count, format: .number)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.orange, in: Capsule())
                        .help("Aktualizacje skilli: \(model.updateAvailable.count), nowe skille w repozytoriach: \(model.upstreamPending.count)")
                        .accessibilityLabel("Aktualizacje skilli: \(model.updateAvailable.count), nowe skille w repozytoriach: \(model.upstreamPending.count)")
                }
                if item == .projects {
                    let attention = model.projectAttention
                    if attention.pending + attention.problems > 0 {
                        Text(attention.pending + attention.problems, format: .number)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(attention.problems > 0 ? Color.orange : Color.accentColor, in: Capsule())
                            .help("Do synchronizacji: \(attention.pending), z problemem: \(attention.problems)")
                            .accessibilityLabel("Projekty do synchronizacji: \(attention.pending), z problemem: \(attention.problems)")
                    }
                    if !model.detectedFolders.isEmpty {
                        Text(model.detectedFolders.count, format: .number)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(.quaternary, in: Capsule())
                            .help("Nowe podfoldery: \(model.detectedFolders.count)")
                    }
                }
            }
            .contentShape(Rectangle())
            .tag(item)
        }.navigationTitle("Agentbox"); Divider(); Text(AppVersion.display).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(12) }.navigationSplitViewColumnWidth(min: 180, ideal: 210) } detail: {
            Group {
                if let serviceError = model.serviceError, model.section != .settings {
                    ContentUnavailableView {
                        Label("Biblioteka niedostępna", systemImage: "externaldrive.badge.exclamationmark")
                    } description: {
                        Text("\(serviceError)\nDane nie zostały zmienione. Podłącz dysk z biblioteką albo wskaż jej folder w Ustawieniach.")
                    } actions: {
                        Button("Otwórz Ustawienia") { model.section = .settings }.buttonStyle(.borderedProminent)
                    }
                } else {
                    switch model.section ?? .library {
                    case .library: LibraryView(model: model, showGit: $showGit)
                    case .projects: ProjectsView(model: model, showProject: $showProject)
                    case .settings: SettingsView(model: model, updater: updater)
                    }
                }
            }
        }
        .overlay(alignment: .bottom) { if !model.message.isEmpty { StatusToast(text: model.message) { model.message = "" } } }
        .task(id: model.message) { let current = model.message; guard !current.isEmpty else { return }; try? await Task.sleep(for: .seconds(4)); guard !Task.isCancelled, model.message == current else { return }; withAnimation { model.message = "" } }
        .overlay { if model.isWorking { WorkingOverlay(progress: model.progress) } }
        .sheet(isPresented: $showGit) { AddGitView { url, path in await model.addGit(url, subpath: path) } }
        .sheet(isPresented: $showProject) {
            ProjectEditor(skills: model.skills, servers: model.mcp.servers, docs: model.docs.docs, claudePlugins: model.claudePluginLibrary, hooks: model.hookLibrary, project: nil, initialSelection: AttachmentSelection(tools: model.enabledTools)) { project, selection in
                await model.addProject(project, selection: selection)
            }
        }
        .sheet(item: $model.updateReview) { plan in SkillUpdatesView(model: model, plan: plan, synchronizing: model.reviewIncludesSync).id(plan.id) }
        .sheet(isPresented: $model.showsHistory) { OperationHistoryView(entries: model.operationLog) }
        .focusedSceneValue(\.appModel, model)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { await model.scanRootsOnActivation() } }
    }
}
