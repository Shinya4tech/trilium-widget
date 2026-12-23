import SwiftUI
import WidgetKit

@main struct TriliumTodoApp: App {
    var body: some Scene {
        WindowGroup("Trilium Widget") { ContentView() }
            .defaultSize(width:480,height:490)
            .windowResizability(.contentMinSize)
            .windowToolbarStyle(.unified)
    }
}

struct ContentView: View {
    @State private var server = ""
    @State private var token = ""
    @State private var heading = "Todo"
    @State private var language:UILanguage = .system
    @State private var languageDraft:UILanguage = .system
    @State private var snapshot:Snapshot?
    @State private var drafts:[Int:String] = [:]
    @State private var checks:[Int:Bool] = [:]
    @State private var additions:[String] = []
    @State private var newTask = ""
    @State private var busy = false
    @State private var settingsOpen = false
    @State private var status = ""
    @State private var isError = false
    @State private var initialized = false
    @FocusState private var addFocused:Bool

    private var readyToAdd:Bool {
        let trimmed = newTask.trimmingCharacters(in:.whitespacesAndNewlines)
        return !trimmed.isEmpty && !trimmed.contains(where:{$0.isNewline}) && trimmed.count <= 3000 && additions.count < 50
    }
    private var dirty:Bool { !drafts.isEmpty || !checks.isEmpty || !additions.isEmpty || !newTask.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty }
    private var t:UILanguage { language }
    private func noteURL(_ snap:Snapshot) -> URL? {
        guard let url = (try? Store.settings())?.url,
              var components = URLComponents(url:url,resolvingAgainstBaseURL:false) else { return nil }
        components.fragment = "root/" + snap.noteID; return components.url
    }

    var body: some View {
        VStack(spacing:0) {
            if let snap = snapshot {
                header(snap)
                Divider()
                taskList(snap)
                Divider()
                newTaskBar
                Divider()
                footer(snap)
            } else {
                VStack(spacing:14) {
                    Image(systemName:"checklist").font(.system(size:34)).foregroundStyle(.secondary)
                    Text(t.text("今日のジャーナル","Today's journal")).font(.title2.weight(.semibold))
                    Text(status.isEmpty ? t.text("Triliumと接続してください。","Connect to your Trilium server.") : status)
                        .foregroundStyle(.secondary).multilineTextAlignment(.center).font(.callout)
                    Button(t.text("接続設定","Connection Settings")) { openSettings() }.disabled(busy)
                    if busy { ProgressView().controlSize(.small) }
                }.padding(30).frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }
        .frame(minWidth:400,minHeight:360)
        .toolbar {
            ToolbarItem(placement:.automatic) {
                Button { runRefresh() } label: { Label(t.text("更新","Refresh"),systemImage:"arrow.clockwise") }.disabled(busy || dirty)
            }
            ToolbarItem(placement:.automatic) {
                Button { openSettings() } label: { Label(t.text("設定","Settings"),systemImage:"gearshape") }.disabled(busy || dirty)
            }
        }
        .sheet(isPresented:$settingsOpen) { settingsSheet }
        .task {
            guard !initialized else { return }; initialized = true
            if let config = try? Store.settings() {
                loadConfig(config); snapshot = Store.cached(); runRefresh()
            } else { openSettings() }
        }
        .onOpenURL { _ in if !dirty && !busy && !settingsOpen { runRefresh() } }
    }
    private func header(_ snap:Snapshot) -> some View {
        let tasks = snap.rows.filter { $0.checked != nil }
        let completed = tasks.filter { checks[$0.id] ?? ($0.checked == true) }.count
        return HStack(alignment:.center) {
            VStack(alignment:.leading,spacing:3) {
                Text(Store.heading).font(.title2.weight(.semibold)).lineLimit(2)
                Text(snap.day).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            if !tasks.isEmpty || !additions.isEmpty {
                VStack(alignment:.trailing,spacing:4) {
                    Text("\(completed) / \(tasks.count + additions.count)").font(.headline.monospacedDigit())
                    ProgressView(value:Double(completed),total:Double(tasks.count+additions.count))
                        .frame(width:96).tint(.accentColor)
                }
            }
        }.padding(.horizontal,20).padding(.vertical,16)
    }
    private func taskList(_ snap:Snapshot) -> some View {
        List {
            if snap.rows.isEmpty && additions.isEmpty {
                Text(t.text("タスクはありません","No tasks yet")).foregroundStyle(.secondary)
            }
            ForEach(snap.rows) { row in
                HStack(spacing:10) {
                    if let checked = row.checked {
                        Toggle("",isOn:Binding(get:{checks[row.id] ?? checked},set:{value in
                            checks[row.id] = value == checked ? nil : value
                        })).labelsHidden().toggleStyle(.checkbox).accessibilityLabel(row.text)
                    } else {
                        Image(systemName:"text.alignleft").foregroundStyle(.secondary)
                    }
                    if row.editable {
                        TextField(t.text("項目","Item"),text:Binding(get:{drafts[row.id] ?? row.text},set:{value in
                            drafts[row.id] = value == row.text ? nil : value
                        })).textFieldStyle(.plain)
                    } else {
                        Text(row.text).frame(maxWidth:.infinity,alignment:.leading)
                        Image(systemName:"lock").foregroundStyle(.secondary).help(t.text("書式を保護するため文字編集不可","Text editing disabled to preserve formatting"))
                    }
                }.padding(.vertical,5)
            }
            ForEach(Array(additions.indices),id:\.self) { i in
                HStack(spacing:10) {
                    Image(systemName:"square").foregroundStyle(.secondary)
                    Text(additions[i]).frame(maxWidth:.infinity,alignment:.leading)
                    Text(t.text("新規","New")).font(.caption).foregroundStyle(.secondary)
                    Button { if additions.indices.contains(i) { additions.remove(at:i) } } label: {
                        Image(systemName:"xmark.circle.fill").foregroundStyle(.secondary)
                    }.buttonStyle(.plain).help(t.text("新規項目を取り消す","Remove new item"))
                }.padding(.vertical,5)
            }
        }.listStyle(.inset).disabled(busy)
    }
    private var newTaskBar: some View {
        HStack(spacing:10) {
            Image(systemName:"plus.circle").foregroundStyle(.secondary).font(.title3)
            TextField(t.text("新しいタスク…","New task…"),text:$newTask)
                .textFieldStyle(.plain).focused($addFocused).onSubmit { if readyToAdd { queueTask() } }
            Button(t.text("追加","Add")) { queueTask() }.disabled(!readyToAdd || busy)
        }.padding(.horizontal,20).padding(.vertical,11).disabled(busy)
    }
    private func footer(_ snap:Snapshot) -> some View {
        VStack(alignment:.leading,spacing:7) {
            if !status.isEmpty || busy {
                HStack(spacing:6) {
                    if busy { ProgressView().controlSize(.small) }
                    else { Image(systemName:isError ? "exclamationmark.circle" : "checkmark.circle").foregroundStyle(.secondary) }
                    Text(status).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
            HStack {
                if let url = noteURL(snap) {
                    Link(destination:url) { Label(t.text("Triliumで開く","Open Trilium"),systemImage:"arrow.up.right.square") }
                }
                Spacer()
                if dirty { Button(t.text("破棄","Discard")) { discard() }.disabled(busy) }
                Button(t.text("変更を保存","Save Changes")) { save(snap) }
                    .buttonStyle(.borderedProminent).disabled(!dirty || busy || (!newTask.isEmpty && !readyToAdd))
            }
        }.padding(.horizontal,20).padding(.vertical,12)
    }
    private var settingsSheet:some View {
        VStack(spacing:0) {
            HStack {
                Text(languageDraft.text("設定","Settings")).font(.title2.bold())
                Spacer()
            }.padding(20)
            Divider()
            Form {
                Section(languageDraft.text("接続","Connection")) {
                    TextField(languageDraft.text("サーバーURL","Server URL"),text:$server,prompt:Text("https://trilium.example.com"))
                    SecureField("ETAPI Token",text:$token)
                }
                Section(languageDraft.text("表示","Appearance")) {
                    TextField(languageDraft.text("タスクの見出し","Task heading"),text:$heading,prompt:Text("Todo"))
                    Text(languageDraft.text("ジャーナルの h1〜h6 の見出しと一致させます。","Match the text of an h1–h6 heading in your journal."))
                        .font(.caption).foregroundStyle(.secondary)
                    Picker(languageDraft.text("言語","Language"),selection:$languageDraft) {
                        Text(languageDraft.text("システム設定","System")).tag(UILanguage.system)
                        Text("日本語").tag(UILanguage.japanese)
                        Text("English").tag(UILanguage.english)
                    }
                }
                if !status.isEmpty, isError {
                    Text(status).foregroundStyle(.secondary).font(.caption)
                }
            }.formStyle(.grouped).padding(.horizontal,8).disabled(busy)
            Divider()
            HStack {
                if busy { ProgressView().controlSize(.small) }
                Spacer()
                Button(languageDraft.text("キャンセル","Cancel")) { settingsOpen = false }.keyboardShortcut(.cancelAction).disabled(busy)
                Button(languageDraft.text("保存して同期","Save & Sync")) { connect() }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    .disabled(busy || server.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || token.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || heading.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }.padding(20)
        }.frame(width:460)
    }
    @MainActor private func loadConfig(_ config:Settings) {
        server = config.server; token = config.token; heading = config.headingText
        language = config.uiLanguage; languageDraft = language
    }
    @MainActor private func openSettings() {
        if let config = try? Store.settings() { loadConfig(config) }
        else { languageDraft = language }
        settingsOpen = true
    }
    @MainActor private func queueTask() {
        guard readyToAdd else { return }
        additions.append(newTask.trimmingCharacters(in:.whitespacesAndNewlines)); newTask = ""; addFocused = true
    }
    @MainActor private func discard() {
        drafts = [:]; checks = [:]; additions = []; newTask = ""
    }
    @MainActor private func accept(_ s:Snapshot) {
        snapshot = s; discard(); status = t.text("同期済み","Synced"); isError = false
    }
    @MainActor private func runRefresh() {
        guard !busy,!dirty else { return }
        busy = true; status = t.text("同期中…","Syncing…"); isError = false
        Task {
            defer { busy = false; WidgetCenter.shared.reloadTimelines(ofKind:Store.widgetKind) }
            do { accept(try await Sync.refresh()) }
            catch { snapshot = Store.cached(); status = localizedError(error,t); isError = true }
        }
    }
    @MainActor private func connect() {
        guard !busy,!dirty else { return }
        let config = Settings(server:server.trimmingCharacters(in:.whitespacesAndNewlines),
                              token:token.trimmingCharacters(in:.whitespacesAndNewlines),
                              heading:heading.trimmingCharacters(in:.whitespacesAndNewlines),language:languageDraft)
        busy = true; status = languageDraft.text("同期中…","Syncing…"); isError = false
        Task {
            defer { busy = false; WidgetCenter.shared.reloadTimelines(ofKind:Store.widgetKind) }
            do {
                let saved = try await Sync.configure(config)
                loadConfig(config); accept(saved); settingsOpen = false
            } catch {
                // The connection can be saved even if the selected heading is not found.
                if let stored = try? Store.settings(), stored == config {
                    loadConfig(stored); settingsOpen = false
                }
                snapshot = Store.cached(); status = localizedError(error,languageDraft); isError = true
            }
        }
    }
    @MainActor private func save(_ s:Snapshot) {
        guard !busy else { return }
        if readyToAdd { queueTask() }
        busy = true; status = t.text("保存中…","Saving…"); isError = false
        let newText = drafts, newChecks = checks, newItems = additions
        Task {
            defer { busy = false; WidgetCenter.shared.reloadTimelines(ofKind:Store.widgetKind) }
            do { accept(try await Sync.mutate(day:s.day,noteID:s.noteID,revision:s.revision,context:s.context,checks:newChecks,texts:newText,additions:newItems)) }
            catch { status = localizedError(error,t) + t.text(" 下書きを破棄して更新できます。"," Discard drafts to refresh."); isError = true }
        }
    }
}
