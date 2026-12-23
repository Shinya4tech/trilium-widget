import Foundation

struct JournalAttribute: Codable {
    let name: String
    let value: String?
    let type: String?
    let noteId: String?
    var isInheritable: Bool?
}
struct JournalNote: Codable {
    let noteId: String
    let title: String?
    let type: String?
    let attributes: [JournalAttribute]?
    let parentNoteIds: [String]?
    let childNoteIds: [String]?
    func label(_ name:String, ownOnly:Bool = false) -> String? {
        let matching = (attributes ?? []).filter { attribute in
            let key = attribute.name.trimmingCharacters(in:.whitespacesAndNewlines).trimmingCharacters(in:CharacterSet(charactersIn:"#"))
            return key.caseInsensitiveCompare(name) == .orderedSame && (attribute.type == nil || attribute.type?.lowercased() == "label")
        }
        func value(_ a:JournalAttribute) -> String? {
            guard let text = a.value?.trimmingCharacters(in:.whitespacesAndNewlines), !text.isEmpty else { return nil }
            return text
        }
        return matching.filter { $0.noteId == nil || $0.noteId == noteId }.compactMap(value).first
            ?? (ownOnly ? nil : matching.compactMap(value).first)
    }
    var color: String? { label("color") ?? label("calendar:color") }
}
struct JournalMark: Codable, Identifiable, Equatable {
    let id: String
    let title: String
    let color: String?
}
struct JournalDay: Codable, Identifiable, Equatable {
    let date: String
    let notes: [JournalMark]
    var id: String { date }
}
struct JournalMonth: Codable {
    let month: String
    let days: [JournalDay]
    let updated: Date
    var error: String?
    var schemaVersion: Int?
    static let currentSchemaVersion = 2
    var notesByDate: [String: [JournalMark]] {
        Dictionary(uniqueKeysWithValues:days.map { ($0.date,$0.notes) })
    }
    // No calls to /calendar/days for arbitrary dates; only existing notes are represented.
    static func build(month:String, notes:[JournalNote], now:Date = Date()) -> JournalMonth {
        var dayNotes: [String: [JournalNote]] = [:]
        var seen = Set<String>()
        let unique = notes.filter { seen.insert($0.noteId).inserted }
        for note in unique {
            guard let date = note.label("dateNote",ownOnly:true),
                  date.hasPrefix(month + "-"), date.count == 10,
                  let number = Int(date.suffix(2)), (1...31).contains(number) else { continue }
            dayNotes[date,default:[]].append(note)
        }
        // Some ETAPI versions return only owned labels. Resolve inheritable
        // colors along the known parent chain without treating every parent color
        // as inherited. Prefer the note's own labels over inherited labels.
        let byID = Dictionary(uniqueKeysWithValues:unique.map { ($0.noteId,$0) })
        var colorCache: [String:String] = [:]
        func inheritedColor(_ note:JournalNote, seen:Set<String>) -> String? {
            guard !seen.contains(note.noteId) else { return nil }
            var visited = seen
            visited.insert(note.noteId)
            let eligible = (note.attributes ?? []).filter { $0.isInheritable == true }
            for key in ["color","calendar:color"] {
                if let a = eligible.first(where:{ $0.name.trimmingCharacters(in:CharacterSet(charactersIn:"#")).caseInsensitiveCompare(key) == .orderedSame && ($0.type == nil || $0.type == "label") }),
                   let value = a.value?.trimmingCharacters(in:.whitespacesAndNewlines), !value.isEmpty { return value }
            }
            for id in note.parentNoteIds ?? [] {
                if let parent = byID[id], let c = inheritedColor(parent,seen:visited) { return c }
            }
            return nil
        }
        func effectiveColor(_ note:JournalNote) -> String? {
            if let cached = colorCache[note.noteId] { return cached }
            let result = note.label("color",ownOnly:true) ?? note.label("calendar:color",ownOnly:true) ?? note.color
                ?? (note.parentNoteIds ?? []).compactMap { byID[$0] }.compactMap { inheritedColor($0,seen:[note.noteId]) }.first
            if let result { colorCache[note.noteId] = result }
            return result
        }
        let days = dayNotes.keys.sorted().map { date -> JournalDay in
            let daily = dayNotes[date] ?? []
            let ids = Set(daily.map(\.noteId))
            let children = Set(daily.flatMap{$0.childNoteIds ?? []})
            let direct = unique.filter { note in
                !ids.contains(note.noteId) &&
                    (children.contains(note.noteId) || !(Set(note.parentNoteIds ?? []).intersection(ids)).isEmpty)
            }
            let marks = (daily + direct).sorted { a,b in
                let left = ids.contains(a.noteId), right = ids.contains(b.noteId)
                if left != right { return left }
                return a.noteId < b.noteId
            }.map { JournalMark(id:$0.noteId,title:$0.title ?? "",color:effectiveColor($0)) }
            return JournalDay(date:date,notes:marks)
        }
        return JournalMonth(month:month,days:days,updated:now,error:nil,schemaVersion:currentSchemaVersion)
    }
}
struct MonthGrid {
    let month: String
    let values: [Int?]
    let title: String
    let weekdays: [String]
    var weekCount:Int { max(4,((values.lastIndex(where:{$0 != nil}) ?? 0)/7)+1) }
    init(date:Date,language:UILanguage,timeZone:TimeZone = .current) {
        var calendar = Calendar(identifier:.gregorian)
        calendar.timeZone = timeZone
        calendar.locale = language.locale
        calendar.firstWeekday = Calendar.current.firstWeekday
        let components = calendar.dateComponents([.year,.month],from:date)
        let first = calendar.date(from:components) ?? date
        let count = calendar.range(of:.day,in:.month,for:first)?.count ?? 31
        let prefix = (calendar.component(.weekday,from:first) - calendar.firstWeekday + 7) % 7
        let cells: [Int?] = Array(repeating:nil,count:prefix) + (1...count).map(Optional.some)
        values = cells + Array(repeating:nil,count:42-cells.count)
        let f = DateFormatter(); f.calendar = calendar; f.timeZone = timeZone; f.locale = language.locale
        f.dateFormat = "yyyy-MM"; month = f.string(from:first)
        f.setLocalizedDateFormatFromTemplate("yMMMM"); title = f.string(from:first)
        let symbols = f.veryShortStandaloneWeekdaySymbols ?? ["S","M","T","W","T","F","S"]
        weekdays = (0..<7).map { symbols[($0 + calendar.firstWeekday - 1) % 7] }
    }
    func key(_ day:Int) -> String { month + String(format:"-%02d",day) }
}
