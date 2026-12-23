import WidgetKit
import SwiftUI
import AppIntents

struct SetTaskIntent: AppIntent {
    static var title: LocalizedStringResource = "Change Todo"
    @Parameter(title:"Day") var day: String
    @Parameter(title:"Note") var noteID: String
    @Parameter(title:"Revision") var revision: String
    @Parameter(title:"Context") var context: String
    @Parameter(title:"Row") var row: Int
    @Parameter(title:"Completed") var completed: Bool
    init() {}
    init(snapshot:Snapshot,row:TodoRow) {
        day = snapshot.day; noteID = snapshot.noteID; revision = snapshot.revision
        context = snapshot.context ?? ""; self.row = row.id; completed = !(row.checked ?? false)
    }
    func perform() async throws -> some IntentResult {
        _ = try? await Sync.mutate(day:day,noteID:noteID,revision:revision,context:context,checks:[row:completed])
        return .result()
    }
}
struct RefreshTodoIntent: AppIntent {
    static var title: LocalizedStringResource = "Refresh Todo"
    @Parameter(title:"Calendar") var includeCalendar: Bool
    init() {}
    init(includeCalendar:Bool) { self.includeCalendar = includeCalendar }
    func perform() async throws -> some IntentResult {
        _ = try? await Sync.refresh()
        if includeCalendar { _ = try? await Sync.refreshMonth(force:true) }
        WidgetCenter.shared.reloadTimelines(ofKind:Store.widgetKind)
        return .result()
    }
}
struct TodoEntry: TimelineEntry {
    let date: Date
    let snapshot: Snapshot?
    let month: JournalMonth?
    let message: String?
    let monthMessage: String?
    let language: UILanguage
    let heading: String
    static var sample: TodoEntry {
        let language = Store.language
        let month = Store.month()
        let marks = [2,5,9,12,16,19,22].map { i in
            JournalDay(date:month + String(format:"-%02d",i),notes:[
                JournalMark(id:"sample\(i)",title:"Journal",color:i.isMultiple(of:2) ? "#4B8FE2" : "#E69138")
            ])
        }
        return .init(date:Date(),snapshot:Snapshot(day:Store.day(),noteID:"preview",revision:"preview",rows:[
            .init(id:0,text:language.text("数学の復習","Review mathematics"),checked:true,editable:true),
            .init(id:1,text:language.text("英単語を確認","Review vocabulary"),checked:false,editable:true),
            .init(id:2,text:language.text("開発タスクを整理","Organize projects"),checked:false,editable:true)
        ],updated:Date(),error:nil,context:nil),month:JournalMonth(month:month,days:marks,updated:Date(),error:nil),message:nil,monthMessage:nil,language:language,heading:Store.heading)
    }
}
struct TodoProvider: TimelineProvider {
    func placeholder(in context:Context) -> TodoEntry { .sample }
    func getSnapshot(in context:Context, completion:@escaping(TodoEntry)->Void) {
        completion(context.isPreview ? .sample : .init(date:Date(),snapshot:Store.cached(),month:context.family == .systemSmall ? nil : Store.cachedMonth(),message:nil,monthMessage:nil,language:Store.language,heading:Store.heading))
    }
    func getTimeline(in context:Context,completion:@escaping(Timeline<TodoEntry>)->Void) {
        Task {
            let language = Store.language
            var snapshot = Store.cached()
            var message:String?
            var month:JournalMonth?
            var monthMessage:String?
            do {
                if let cached = snapshot, cached.error == nil, Date().timeIntervalSince(cached.updated) < 60 {
                    snapshot = cached
                } else {
                    snapshot = try await Sync.refresh()
                }
            } catch {
                snapshot = Store.cached(); message = localizedError(error,language)
            }
            if context.family != .systemSmall {
                do { month = try await Sync.refreshMonth() }
                catch { month = Store.cachedMonth(); monthMessage = localizedError(error,language) }
            }
            let now = Date()
            let entry = TodoEntry(date:now,snapshot:snapshot,month:month,message:message,monthMessage:monthMessage,language:language,heading:Store.heading)
            let midnight = Calendar.current.startOfDay(for:now)
            let nextDay = Calendar.current.date(byAdding:.day,value:1,to:midnight) ?? now.addingTimeInterval(1800)
            let rollover = TodoEntry(date:nextDay,snapshot:nil,month:Store.month(nextDay) == month?.month ? month : nil,message:language.text("今日のタスクを更新","Refresh today's tasks"),monthMessage:nil,language:language,heading:entry.heading)
            completion(Timeline(entries:[entry,rollover],policy:.after(min(now.addingTimeInterval(1800),nextDay))))
        }
    }
}

// Draw the physical length, not a tinted, opaque track. The unfilled area stays
// transparent even when WidgetKit remaps all foreground colors to monochrome.
struct TaskProgressBar: View {
    var completed:Int
    var total:Int
    @Environment(\.widgetRenderingMode) var mode
    private var fraction:CGFloat {
        total <= 0 ? 0 : max(0,min(1,CGFloat(completed)/CGFloat(total)))
    }
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment:.leading) {
                Capsule().strokeBorder(Color.primary.opacity(0.28),lineWidth:0.8)
                if fraction > 0 {
                    Capsule().fill(mode == .fullColor ? Color.accentColor : Color.primary)
                        .frame(width:geo.size.width * fraction)
                }
            }
        }
        .frame(height:5)
        .accessibilityLabel(Text("\(completed)/\(total)"))
    }
}

struct TodoPanel: View {
    let entry:TodoEntry
    let limit:Int
    let calendarVisible:Bool
    private var language:UILanguage { entry.language }
    private let editURL = URL(string:"triliumtodo://edit")!
    var body: some View {
        VStack(alignment:.leading,spacing:4) {
            HStack(spacing:5) {
                Image(systemName:"checklist").foregroundStyle(.secondary)
                Text(entry.heading).font(.headline).lineLimit(1)
                Spacer(minLength:0)
                Button(intent:RefreshTodoIntent(includeCalendar:calendarVisible)) {
                    Image(systemName:"arrow.clockwise").font(.caption.weight(.medium))
                }.buttonStyle(.plain).accessibilityLabel(language.text("同期","Refresh"))
                Link(destination:editURL) {
                    Image(systemName:"square.and.pencil").font(.caption.weight(.medium))
                }.foregroundStyle(.secondary).accessibilityLabel(language.text("編集","Edit"))
            }
            if let snap = entry.snapshot {
                let tasks = snap.rows.filter{$0.checked != nil}
                let completed = tasks.filter{$0.checked == true}.count
                if !tasks.isEmpty {
                    HStack(spacing:6) {
                        TaskProgressBar(completed:completed,total:tasks.count)
                        Text("\(completed)/\(tasks.count)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                if snap.rows.isEmpty {
                    Text(language.text("タスクはありません","No tasks")).font(.caption).foregroundStyle(.secondary)
                }
                ForEach(snap.rows.prefix(limit)) { row in
                    HStack(spacing:6) {
                        if let checked = row.checked {
                            Button(intent:SetTaskIntent(snapshot:snap,row:row)) {
                                Image(systemName:checked ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(checked ? Color.accentColor : Color.secondary)
                                    .font(.system(size:14))
                            }.buttonStyle(.plain).accessibilityLabel(language.text(checked ? "未完了にする" : "完了にする",checked ? "Mark incomplete" : "Mark complete"))
                        } else {
                            Image(systemName:"text.alignleft").foregroundStyle(.secondary).font(.caption)
                        }
                        Link(destination:editURL) {
                            Text(row.text.isEmpty ? language.text("（空の項目）","(Empty item)") : row.text)
                                .font(.subheadline).strikethrough(row.checked == true)
                                .foregroundStyle(row.checked == true ? Color.secondary : Color.primary)
                                .lineLimit(1)
                        }
                        Spacer(minLength:0)
                    }
                }
                Spacer(minLength:0)
                HStack {
                    if entry.message != nil || snap.error != nil {
                        Label(language.text("未同期","Out of sync"),systemImage:"exclamationmark.circle").lineLimit(1)
                    } else {
                        Text(snap.updated,style:.time)
                    }
                    Spacer(minLength:0)
                    if snap.rows.count > limit { Text("+\(snap.rows.count-limit)") }
                }.font(.caption2).foregroundStyle(.secondary)
            } else {
                Spacer(minLength:0)
                Text(entry.message ?? language.text("アプリで接続設定","Configure in app")).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                Link(language.text("開く","Open"),destination:editURL).font(.caption.weight(.medium))
                Spacer(minLength:0)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }
}

struct JournalCalendarPanel: View {
    let entry:TodoEntry
    let compact:Bool
    @Environment(\.widgetRenderingMode) var rendering

    // Parse Trilium's hex, legacy named and rgb()/rgba() note colors.
    // A neutral marker means an existing note with no recognized color.
    private func markerColor(_ color:String?) -> Color {
        guard rendering == .fullColor else { return Color.primary.opacity(0.85) }
        guard let raw = color?.trimmingCharacters(in:.whitespacesAndNewlines).lowercased(), !raw.isEmpty else {
            return Color.secondary.opacity(0.65)
        }
        let named:[String:Color] = ["red":.red,"orange":.orange,"yellow":.yellow,"green":.green,"blue":.blue,
            "purple":.purple,"pink":.pink,"gray":.gray,"grey":.gray,"black":.black,"white":.white,
            "teal":.teal,"cyan":.cyan,"indigo":.indigo,"brown":.brown,"magenta":.pink,"lime":.green,
            "aqua":.cyan,"fuchsia":.pink,"navy":Color(red:0,green:0,blue:0.5),
            "maroon":Color(red:0.5,green:0,blue:0),"olive":Color(red:0.5,green:0.5,blue:0)]
        if let found = named[raw] { return found }
        var hex = raw.hasPrefix("#") ? String(raw.dropFirst()) : raw
        if hex.count == 3 || hex.count == 4 {
            hex = hex.map { String(repeating:String($0),count:2) }.joined()
        }
        if (hex.count == 6 || hex.count == 8), let n = UInt32(hex,radix:16) {
            let rgb = hex.count == 8 ? n >> 8 : n
            return Color(red:Double((rgb >> 16)&255)/255,green:Double((rgb >> 8)&255)/255,blue:Double(rgb&255)/255)
                .opacity(hex.count == 8 ? Double(n&255)/255 : 1)
        }
        if (raw.hasPrefix("rgb(") || raw.hasPrefix("rgba(")), raw.hasSuffix(")"),
           let start = raw.firstIndex(of:"(") {
            let parts = raw[raw.index(after:start)..<raw.index(before:raw.endIndex)]
                .split(whereSeparator:{ $0 == "," || $0 == "/" || $0.isWhitespace }).map(String.init)
            func channel(_ v:String) -> Double? {
                if v.hasSuffix("%"), let number = Double(v.dropLast()) { return min(1,max(0,number/100)) }
                if let number = Double(v) { return min(1,max(0,number/255)) }
                return nil
            }
            if parts.count >= 3, let r = channel(parts[0]), let g = channel(parts[1]), let b = channel(parts[2]) {
                let alpha:Double
                if parts.count >= 4 {
                    alpha = parts[3].hasSuffix("%") ? (Double(parts[3].dropLast()) ?? 100)/100 : (Double(parts[3]) ?? 1)
                } else { alpha = 1 }
                return Color(red:r,green:g,blue:b).opacity(max(0,min(1,alpha)))
            }
        }
        return Color.secondary.opacity(0.65)
    }
    private func noteURL(_ id:String,base:URL?) -> URL? {
        guard id.range(of:"^[A-Za-z0-9_-]+$",options:.regularExpression) != nil,
              let base,
              var components = URLComponents(url:base,resolvingAgainstBaseURL:false) else { return nil }
        components.fragment = "root/" + id; return components.url
    }
    private func dateText(_ day:Int,today:Bool,diameter:CGFloat,hasMarks:Bool) -> some View {
        let numeral = Text("\(day)")
            .font(.system(size:min(compact ? 10 : 12,diameter * 0.66),weight:today ? .semibold : .regular,design:.rounded))
            .monospacedDigit()
            .fixedSize()
        // Constrain the circle independently of the text and its parent Link.
        // An overlay cannot expand the circle's layout bounds.
        return Color.clear.frame(width:diameter,height:diameter)
            .overlay {
                if today {
                    if rendering == .fullColor {
                        Circle().fill(Color.accentColor)
                            .frame(width:diameter,height:diameter)
                            .overlay { numeral.foregroundStyle(Color.white) }
                    } else {
                        Circle().fill(Color.primary)
                            .frame(width:diameter,height:diameter)
                            .overlay { numeral.foregroundStyle(Color.primary).blendMode(.destinationOut) }
                            .compositingGroup()
                    }
                } else {
                    numeral.foregroundStyle(hasMarks ? Color.primary : Color.secondary)
                }
            }
    }
    private func dayContent(_ day:Int, marks:[JournalMark],grid:MonthGrid,cellWidth:CGFloat,rowHeight:CGFloat) -> some View {
        let today = grid.key(day) == Store.day(entry.date)
        let barHeight:CGFloat = compact ? 2.5 : 3.5
        let barGap:CGFloat = compact ? 1.5 : 2.5
        let diameter = max(1,min(cellWidth - 1,rowHeight - barHeight - barGap,compact ? 19 : 24))
        let barWidth = max(1,min(cellWidth * 0.78,compact ? 19 : 34))
        let maxBars = compact ? 3 : 5
        // Colored notes take priority over uncolored ones when space is limited;
        // the daily note still remains the tap target.
        let colored = marks.filter { !($0.color?.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ?? true) }
        let plain = marks.filter { $0.color?.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ?? true }
        let visible = Array((colored + plain).prefix(maxBars))
        return VStack(spacing:barGap) {
            dateText(day,today:today,diameter:diameter,hasMarks:!marks.isEmpty)
            HStack(spacing:1) {
                ForEach(visible) { mark in
                    Capsule().fill(markerColor(mark.color))
                        .frame(maxWidth:.infinity)
                }
            }
            .frame(width:barWidth,height:barHeight)
            .accessibilityHidden(true)
        }
        .frame(width:cellWidth,height:rowHeight,alignment:.center)
        .accessibilityLabel(grid.key(day) + " " + marks.map(\.title).joined(separator:", "))
    }
    @ViewBuilder private func cell(_ value:Int?,grid:MonthGrid,markers:[String:[JournalMark]],base:URL?,cellWidth:CGFloat,rowHeight:CGFloat) -> some View {
        if let day = value {
            let marks = markers[grid.key(day)] ?? []
            if let first = marks.first,let url = noteURL(first.id,base:base) {
                Link(destination:url) { dayContent(day,marks:marks,grid:grid,cellWidth:cellWidth,rowHeight:rowHeight) }.buttonStyle(.plain)
            } else { dayContent(day,marks:marks,grid:grid,cellWidth:cellWidth,rowHeight:rowHeight) }
        } else { Color.clear.frame(width:cellWidth,height:rowHeight) }
    }
    var body: some View {
        let grid = MonthGrid(date:entry.date,language:entry.language)
        let markers = entry.month?.month == grid.month ? (entry.month?.notesByDate ?? [:]) : [:]
        let base = (try? Store.settings())?.url
        GeometryReader { proxy in
            let titleHeight:CGFloat = compact ? 14 : 17
            let weekdayHeight:CGFloat = compact ? 11 : 13
            let titleGap:CGFloat = compact ? 3 : 5
            let weekdayGap:CGFloat = compact ? 5 : 7
            let rowGap:CGFloat = compact ? 2 : 3
            let cellWidth = proxy.size.width / 7
            let fixed = titleHeight + weekdayHeight + titleGap + weekdayGap + CGFloat(grid.weekCount - 1) * rowGap
            let rowHeight = max(1,(proxy.size.height - fixed) / CGFloat(grid.weekCount))
            VStack(alignment:.leading,spacing:0) {
                HStack(spacing:3) {
                    Text(grid.title).font(.system(size:compact ? 12 : 14,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength:0)
                    if entry.monthMessage != nil || entry.month?.error != nil || entry.month == nil {
                        Image(systemName:"exclamationmark.circle").font(.caption2).foregroundStyle(.secondary)
                            .accessibilityLabel(entry.language.text("カレンダー未同期","Calendar not synced"))
                    }
                }.frame(height:titleHeight)
                Spacer().frame(height:titleGap)
                HStack(spacing:0) {
                    ForEach(0..<7,id:\.self) { i in
                        Text(grid.weekdays[i]).font(.system(size:compact ? 9 : 11,weight:.medium))
                            .foregroundStyle(.secondary).frame(width:cellWidth,height:weekdayHeight)
                    }
                }
                Spacer().frame(height:weekdayGap)
                VStack(spacing:rowGap) {
                    ForEach(0..<grid.weekCount,id:\.self) { row in
                        HStack(spacing:0) {
                            ForEach(0..<7,id:\.self) { col in
                                cell(grid.values[row*7+col],grid:grid,markers:markers,base:base,cellWidth:cellWidth,rowHeight:rowHeight)
                            }
                        }.frame(height:rowHeight)
                    }
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        }
    }
}
struct TodoWidgetView: View {
    let entry: TodoEntry
    @Environment(\.widgetFamily) var family
    @Environment(\.widgetContentMargins) var systemMargins
    private var margins:EdgeInsets {
        if family == .systemSmall { return systemMargins }
        return EdgeInsets(top:max(6,systemMargins.top-7),leading:systemMargins.leading,
                          bottom:max(6,systemMargins.bottom-7),trailing:systemMargins.trailing)
    }
    var body: some View {
        Group {
            switch family {
            case .systemMedium:
                HStack(spacing:10) {
                    TodoPanel(entry:entry,limit:3,calendarVisible:true)
                    Divider()
                    JournalCalendarPanel(entry:entry,compact:true)
                }
            case .systemLarge:
                GeometryReader { geo in
                    VStack(spacing:6) {
                        TodoPanel(entry:entry,limit:geo.size.height >= 325 ? 4 : 3,calendarVisible:true)
                        Divider()
                        JournalCalendarPanel(entry:entry,compact:false)
                            .frame(height:geo.size.height * 0.56)
                    }
                }
            default:
                TodoPanel(entry:entry,limit:2,calendarVisible:false)
            }
        }
        .padding(margins)
        .widgetURL(URL(string:"triliumtodo://edit")!)
        .containerBackground(.fill.tertiary,for:.widget)
    }
}
@main struct TriliumTodoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind:Store.widgetKind,provider:TodoProvider()) { entry in TodoWidgetView(entry:entry) }
            .configurationDisplayName("Trilium Widget")
            .description("Journal tasks and calendar")
            .supportedFamilies([.systemSmall,.systemMedium,.systemLarge])
            .contentMarginsDisabled()
    }
}
