import Foundation
import Darwin
import CryptoKit

struct Settings: Codable, Equatable {
    let server: String
    let token: String
    var heading: String?
    var language: UILanguage?
    var headingText: String { heading?.trimmingCharacters(in:.whitespacesAndNewlines).nonEmpty ?? "Todo" }
    var uiLanguage: UILanguage { language ?? .system }
    var context: String {
        SHA256.hash(data:Data((server + "\n" + token + "\n" + headingText).utf8)).map { String(format:"%02x",$0) }.joined()
    }
    var url: URL? {
        guard let c = URLComponents(string: server), c.scheme?.lowercased() == "https",
              c.host != nil, c.user == nil, c.password == nil, c.query == nil, c.fragment == nil else { return nil }
        return c.url
    }
}
private extension String { var nonEmpty: String? { isEmpty ? nil : self } }
struct Snapshot: Codable {
    let day: String
    let noteID: String
    let revision: String
    let rows: [TodoRow]
    let updated: Date
    var error: String?
    var context: String?
}

enum Store {
    static let widgetKind = "TriliumTodo"
    static func day(_ now: Date = Date()) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier:.gregorian); f.locale = Locale(identifier:"en_US_POSIX")
        f.timeZone = .current; f.dateFormat = "yyyy-MM-dd"
        return f.string(from:now)
    }
    static func month(_ now:Date = Date()) -> String { String(day(now).prefix(7)) }
    static var language: UILanguage { (try? settings())?.uiLanguage ?? .system }
    static var heading: String { (try? settings())?.headingText ?? "Todo" }
    static func folder() throws -> URL {
        guard let id = Bundle.main.object(forInfoDictionaryKey:"SharedGroupID") as? String,
              let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:id) else { throw TodoError.setup }
        return url
    }
    static func read<T:Decodable>(_ name:String, as type:T.Type) throws -> T {
        try JSONDecoder().decode(type,from:Data(contentsOf:folder().appendingPathComponent(name)))
    }
    static func write<T:Encodable>(_ value:T, _ name:String) throws {
        let url = try folder().appendingPathComponent(name)
        try JSONEncoder().encode(value).write(to:url,options:.atomic)
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
    }
    static func settings() throws -> Settings {
        guard let value = try? read("settings.json",as:Settings.self), value.url != nil, !value.token.isEmpty else { throw TodoError.setup }
        return value
    }
    static func cached() -> Snapshot? {
        guard let config = try? settings(), let s = try? read("snapshot.json",as:Snapshot.self), s.day == day(), s.context == config.context else { return nil }
        return s
    }
    static func cachedMonth() -> JournalMonth? {
        guard let value = try? read("month.json",as:JournalMonth.self), value.month == month(), value.schemaVersion == JournalMonth.currentSchemaVersion else { return nil }
        return value
    }
    static func clear(_ name:String) throws {
        let file = try folder().appendingPathComponent(name)
        if FileManager.default.fileExists(atPath:file.path) { try FileManager.default.removeItem(at:file) }
    }
    // Serialize writers across the app and widget extension without a resident process.
    static func locked<T>(_ body: () async throws -> T) async throws -> T {
        let path = try folder().appendingPathComponent("sync.lock").path
        let fd = open(path,O_CREAT | O_RDWR,0o600)
        guard fd >= 0 else { throw TodoError.setup }
        defer { close(fd) }
        var acquired = flock(fd,LOCK_EX | LOCK_NB) == 0
        for _ in 0..<8 {
            if acquired { break }
            try await Task.sleep(nanoseconds:150_000_000)
            acquired = flock(fd,LOCK_EX | LOCK_NB) == 0
        }
        guard acquired else { throw TodoError.busy }
        defer { flock(fd,LOCK_UN) }
        return try await body()
    }
}

final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void) {
        completionHandler(nil)
    }
}
struct API {
    let settings: Settings
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 10; c.timeoutIntervalForResource = 15
        c.urlCache = nil; c.httpCookieStorage = nil
        return URLSession(configuration:c,delegate:NoRedirect(),delegateQueue:nil)
    }()
    func request(_ path:[String], body:String? = nil, query:[URLQueryItem] = []) async throws -> Data {
        guard var url = settings.url else { throw TodoError.invalidURL }
        for part in ["etapi"] + path { url.appendPathComponent(part) }
        if !query.isEmpty {
            guard var components = URLComponents(url:url,resolvingAgainstBaseURL:false) else { throw TodoError.invalidURL }
            components.queryItems = query
            // Foundation leaves '+' literal in query values. Express/form
            // decoding can interpret that as space; escape it explicitly.
            if let encoded = components.percentEncodedQuery {
                components.percentEncodedQuery = encoded.replacingOccurrences(of:"+",with:"%2B")
            }
            guard let fullURL = components.url else { throw TodoError.invalidURL }
            url = fullURL
        }
        var req = URLRequest(url:url)
        req.setValue(settings.token,forHTTPHeaderField:"Authorization")
        if let body {
            req.httpMethod = "PUT"
            req.httpBody = Data(body.utf8)
            req.setValue("text/plain; charset=utf-8",forHTTPHeaderField:"Content-Type")
        }
        let (data,response) = try await Self.session.data(for:req)
        guard let http = response as? HTTPURLResponse else { throw TodoError.response(0) }
        guard (200..<300).contains(http.statusCode) else { throw TodoError.response(http.statusCode) }
        return data
    }
    private struct Note: Decodable { let noteId:String; let type:String }
    func noteID(day:String) async throws -> String {
        let note = try JSONDecoder().decode(Note.self,from:await request(["calendar","days",day]))
        guard note.type == "text", note.noteId.range(of:"^[A-Za-z0-9_-]+$",options:.regularExpression) != nil else { throw TodoError.unsupported }
        return note.noteId
    }
    private struct SearchResponse: Decodable { let results:[JournalNote] }
    private func searchMonth(_ root:String, expression:String) async throws -> [JournalNote] {
        let response = try JSONDecoder().decode(SearchResponse.self,from:await request(["notes"],query:[
            URLQueryItem(name:"search",value:expression),
            URLQueryItem(name:"ancestorNoteId",value:root),
            URLQueryItem(name:"fastSearch",value:"true"),
            URLQueryItem(name:"includeArchivedNotes",value:"true"),
            URLQueryItem(name:"limit",value:"500")
        ]))
        guard response.results.count < 500 else { throw TodoError.unsupported }
        return response.results
    }
    private func metadata(_ id:String) async throws -> JournalNote {
        guard id.range(of:"^[A-Za-z0-9_-]+$",options:.regularExpression) != nil else { throw TodoError.unsupported }
        return try JSONDecoder().decode(JournalNote.self,from:await request(["notes",id]))
    }
    func journalMonth(_ month:String) async throws -> JournalMonth {
        let root = try JSONDecoder().decode(JournalNote.self,from:await request(["calendar","months",month]))
        // One inexpensive scoped search, without the '+' in the previous regex.
        var notes:[JournalNote]
        do { notes = try await searchMonth(root.noteId,expression:"note.noteId %= '.'") }
        catch TodoError.response(let code) where code == 400 || code == 422 {
            notes = []
        }
        func dayNote(_ note:JournalNote) -> Bool {
            guard let date = note.label("dateNote",ownOnly:true) else { return false }
            return date.hasPrefix(month + "-") && date.count == 10
        }
        // If the server's noteId search omits the day notes, use the documented
        // dateNote prefix search before filling missing child metadata.
        let current = Store.cached()
        if !notes.contains(where:dayNote) || (current.map { snap in snap.day.hasPrefix(month + "-") && !notes.contains(where:{$0.noteId == snap.noteID && dayNote($0)}) } ?? false) {
            let dated = try await searchMonth(root.noteId,expression:"#dateNote =* '" + month + "-'")
            var merged = Dictionary(notes.map { ($0.noteId,$0) },uniquingKeysWith:{ first,_ in first })
            for note in dated { merged[note.noteId] = note }
            notes = Array(merged.values)
        }
        var byID = Dictionary(notes.map { ($0.noteId,$0) },uniquingKeysWith:{ first,_ in first })
        byID[root.noteId] = root
        // Recover absent metadata for existing dates/children; never call the
        // auto-creating calendar/days endpoint for other dates.
        var fetchedCount = 0
        // Two passes also recover children discovered from fallback day metadata.
        for _ in 0..<2 {
            var required = Set(byID.values.filter(dayNote).flatMap { $0.childNoteIds ?? [] })
            required.formUnion(byID.values.filter { $0.attributes == nil }.map(\.noteId))
            required.formUnion(root.childNoteIds ?? [])
            if let current, current.day.hasPrefix(month + "-"), byID[current.noteID] == nil {
                required.insert(current.noteID)
            }
            let ids = required.filter { byID[$0] == nil || byID[$0]?.attributes == nil }.sorted()
            guard fetchedCount + ids.count <= 64 else { throw TodoError.unsupported }
            if ids.isEmpty { break }
            fetchedCount += ids.count
            // Only fallback cases incur extra reads; cap concurrency and total requests.
            for offset in stride(from:0,to:ids.count,by:4) {
                let batch = Array(ids[offset..<min(offset+4,ids.count)])
                let fetched = try await withThrowingTaskGroup(of:JournalNote.self) { group in
                    for id in batch { group.addTask { try await self.metadata(id) } }
                    var output:[JournalNote] = []
                    for try await note in group { output.append(note) }
                    return output
                }
                for note in fetched { byID[note.noteId] = note }
            }
        }
        let value = JournalMonth.build(month:month,notes:Array(byID.values))
        if let current, current.day.hasPrefix(month + "-"),
           !value.days.contains(where:{ $0.date == current.day && $0.notes.contains(where:{ $0.id == current.noteID }) }) {
            throw TodoError.unsupported
        }
        return value
    }
    func html(_ note:String) async throws -> String {
        guard let html = String(data:try await request(["notes",note,"content"]),encoding:.utf8) else { throw TodoError.invalidHTML }
        return html
    }
}

enum Sync {
    private static func snapshot(_ doc:TodoHTML, day:String, id:String, settings:Settings) -> Snapshot {
        Snapshot(day:day,noteID:id,revision:doc.revision,rows:doc.rows,updated:Date(),error:nil,context:settings.context)
    }
    static func configure(_ settings:Settings) async throws -> Snapshot {
        guard settings.url != nil, !settings.token.isEmpty, !settings.token.contains(where:{$0.isNewline}), settings.headingText.count <= 200 else { throw TodoError.invalidURL }
        return try await Store.locked {
            let api = API(settings:settings), day = Store.day()
            let old = try? Store.settings()
            // Language / heading can be changed even while offline on an existing connection.
            if old?.server != settings.server || old?.token != settings.token {
                _ = try await api.request(["app-info"])
                try Store.clear("month.json")
            }
            if old?.context != settings.context { try Store.clear("snapshot.json") }
            try Store.write(settings,"settings.json")
            return try await fetch(api,day:day)
        }
    }
    private static func fetch(_ api:API,day:String) async throws -> Snapshot {
        let id = try await api.noteID(day:day)
        let doc = try TodoHTML(await api.html(id),headingText:api.settings.headingText)
        let value = snapshot(doc,day:day,id:id,settings:api.settings)
        try Store.write(value,"snapshot.json")
        return value
    }
    static func refresh() async throws -> Snapshot {
        try await Store.locked {
            do { return try await fetch(API(settings:Store.settings()),day:Store.day()) }
            catch {
                if var old = Store.cached() { old.error = localizedError(error, Store.language); try? Store.write(old,"snapshot.json") }
                throw error
            }
        }
    }
    static func refreshMonth(force:Bool = false) async throws -> JournalMonth {
        try await Store.locked {
            if !force, let cached = Store.cachedMonth(), cached.error == nil,
               Date().timeIntervalSince(cached.updated) < 3600 { return cached }
            do {
                let value = try await API(settings:Store.settings()).journalMonth(Store.month())
                try Store.write(value,"month.json")
                return value
            } catch {
                if var old = Store.cachedMonth() {
                    old.error = localizedError(error,Store.language)
                    try? Store.write(old,"month.json")
                }
                throw error
            }
        }
    }
    static func mutate(day:String, noteID:String, revision:String, context:String?, checks:[Int:Bool] = [:], texts:[Int:String] = [:], additions:[String] = []) async throws -> Snapshot {
        try await Store.locked {
            do {
                guard day == Store.day() else { throw TodoError.conflict }
                let api = API(settings:try Store.settings())
                guard context == api.settings.context else { throw TodoError.conflict }
                let id = try await api.noteID(day:day)
                guard id == noteID else { throw TodoError.conflict }
                let original = try await api.html(id)
                let parsed = try TodoHTML(original,headingText:api.settings.headingText)
                guard parsed.revision == revision else {
                    try Store.write(snapshot(parsed,day:day,id:id,settings:api.settings),"snapshot.json")
                    throw TodoError.conflict
                }
                let changed = try parsed.applying(checks:checks,texts:texts,additions:additions)
                if original != changed {
                    // ETAPI offers whole-note PUT, not compare-and-swap. Recheck before writing.
                    guard try await api.html(id) == original, Store.day() == day else { throw TodoError.conflict }
                    _ = try await api.request(["notes",id,"content"],body:changed)
                }
                let confirmed = try TodoHTML(await api.html(id),headingText:api.settings.headingText)
                let value = snapshot(confirmed,day:day,id:id,settings:api.settings)
                try Store.write(value,"snapshot.json")
                return value
            } catch {
                if var old = Store.cached() { old.error = localizedError(error, Store.language); try? Store.write(old,"snapshot.json") }
                throw error
            }
        }
    }
}
