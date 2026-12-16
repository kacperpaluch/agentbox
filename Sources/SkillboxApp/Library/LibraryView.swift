import SwiftUI
import SkillboxCore

/// One library, five kinds of entry.
///
/// The search field and the tag filter live here rather than in each pane, so switching kinds keeps
/// the question you were asking ("everything tagged `web`") instead of resetting it — and MCP servers
/// and documents gain the search and tag filtering that only skills used to have.
///
/// The detail side stays per-kind on purpose: a `SKILL.md` preview, an MCP server form and a document
/// editor are genuinely different things, and merging them would cost clarity to save nothing.
struct LibraryView: View {
    let model: AppModel
    @Binding var showGit: Bool
    /// Remembered between launches: someone working with MCP servers should not start on skills.
    @AppStorage("AgentboxLibraryKind") private var kind: LibraryKind = .skills
    @State private var search = ""
    @State private var selectedTag = ""
    @State private var showTags = false

    /// Every tag in use by the kind on screen. Kept per-kind: offering an MCP tag while browsing
    /// documents would only ever filter the list down to nothing.
    private var tags: [String] {
        switch kind {
        case .skills: Array(Set(model.skills.flatMap(\.tags))).sorted()
        case .mcp: Array(Set(model.mcp.servers.flatMap { $0.tags ?? [] })).sorted()
        case .docs: Array(Set(model.docs.docs.flatMap(\.tags))).sorted()
        case .plugins, .hooks: []
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            kindPicker
            Divider()
            switch kind {
            case .skills: SkillsPane(model: model, showGit: $showGit, search: search, selectedTag: selectedTag)
            case .mcp: MCPPane(model: model, search: search, selectedTag: selectedTag)
            case .docs: DocsPane(model: model, search: search, selectedTag: selectedTag)
            case .plugins: ClaudePluginLibraryPane(model: model, search: search)
            case .hooks: HookLibraryPane(model: model, search: search)
            }
        }
        .navigationTitle("Biblioteka")
        .searchable(text: $search, prompt: searchPrompt)
        .onChange(of: kind) { selectedTag = "" }
        .sheet(isPresented: $showTags) { TagManagerView(model: model) }
    }

    private var searchPrompt: String {
        switch kind {
        case .skills: "Nazwa, tag lub treść SKILL.md"
        case .mcp: "Nazwa lub tag serwera"
        case .docs: "Nazwa, tag lub treść dokumentu"
        case .plugins: "Nazwa pluginu lub marketplace"
        case .hooks: "Nazwa, zdarzenie lub komenda"
        }
    }

    private var kindPicker: some View {
        HStack(spacing: Space.row) {
            Picker("", selection: $kind) {
                ForEach(LibraryKind.allCases) { item in
                    Label(item.rawValue, systemImage: item.icon).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 400)

            if !tags.isEmpty {
                Picker("Tag", selection: $selectedTag) {
                    Text("Wszystkie tagi").tag("")
                    ForEach(tags, id: \.self) { Text("#\($0)").tag($0) }
                }
                .frame(maxWidth: 210)
            }
            // Hooks have no tags, so renaming tags means nothing on their tab.
            if kind != .hooks {
                Button { showTags = true } label: { Label("Tagi…", systemImage: "tag") }
                    .help("Zmień nazwę tagu albo połącz dwa tagi w całej bibliotece")
            }
            Spacer()
        }
        .padding(.horizontal, Space.page)
        .padding(.vertical, Space.row)
    }
}
