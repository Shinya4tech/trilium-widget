import Foundation
import CryptoKit

struct TodoRow: Codable, Identifiable, Equatable {
    let id: Int
    let text: String
    let checked: Bool?
    let editable: Bool
}

enum TodoError: LocalizedError {
    case invalidHTML, missingHeading, duplicateHeading, unsupported, conflict, setup, busy, response(Int), invalidURL, noCache
    var errorDescription: String? {
        switch self {
        case .invalidHTML: return "HTMLの構造を安全に解析できません。Triliumで開いてください。"
        case .missingHeading: return "今日のノートに Todo 見出しがありません。"
        case .duplicateHeading: return "Todo 見出しが複数あるため編集できません。"
        case .unsupported: return "この項目は安全に編集できません。"
        case .conflict: return "Trilium側で変更がありました。更新してからやり直してください。"
        case .setup: return "アプリで接続設定を完了してください。"
        case .busy: return "同期中です。少し待って再試行してください。"
        case .response(let code): return "Triliumへの接続エラー (HTTP \(code))"
        case .invalidURL: return "有効なHTTPSのサーバーURLを入力してください。"
        case .noCache: return "今日のデータがまだありません。"
        }
    }
}

// A deliberately conservative source-range parser. It never serializes the DOM.
// Only the checked attribute or a plain text span is patched.
struct TodoHTML {
    private final class Node {
        let tag: String
        let opening: NSRange
        var closing: NSRange
        weak var parent: Node?
        var children: [Node] = []
        init(_ tag: String, _ opening: NSRange, parent: Node?) {
            self.tag = tag; self.opening = opening; self.closing = NSRange(location: NSMaxRange(opening), length: 0); self.parent = parent
        }
        var inner: NSRange { NSRange(location: NSMaxRange(opening), length: closing.location - NSMaxRange(opening)) }
        var outer: NSRange { NSRange(location: opening.location, length: NSMaxRange(closing) - opening.location) }
        var descendants: [Node] { children.flatMap { [$0] + $0.descendants } }
    }
    private struct Location {
        let row: TodoRow
        let check: NSRange?
        let text: NSRange?
    }
    private let source: NSString
    private let locations: [Location]
    private let additionOffset: Int
    private let appendToList: Bool
    let revision: String
    var rows: [TodoRow] { locations.map(\.row) }
    private static let token = try! NSRegularExpression(pattern: #"<!--[\s\S]*?-->|<![^>]*>|</?[A-Za-z][A-Za-z0-9:_-]*(?:"[^"]*"|'[^']*'|[^'"><])*>"#)
    private static let name = try! NSRegularExpression(pattern: #"^</?([A-Za-z][A-Za-z0-9:_-]*)"#)
    private static let attrs = try! NSRegularExpression(pattern: #"\s+([^\s=/>]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+)))?"#)
    private static let voids: Set<String> = ["area","base","br","col","embed","hr","img","input","link","meta","param","source","track","wbr"]
    private static func attributes(_ tag: String) -> [(name: String, value: String, range: NSRange)] {
        let s = tag as NSString
        guard let head = name.firstMatch(in: tag, range: NSRange(location: 0,length:s.length)) else { return [] }
        return attrs.matches(in: tag, range: NSRange(location: NSMaxRange(head.range), length: s.length - NSMaxRange(head.range))).map { m in
            let value = (2...4).map { m.range(at:$0) }.first { $0.location != NSNotFound }
            return (s.substring(with:m.range(at:1)).lowercased(), value.map { s.substring(with:$0) } ?? "", m.range)
        }
    }
    static func decode(_ text: String) -> String {
        let s = NSMutableString(string:text)
        let re = try! NSRegularExpression(pattern:#"&(#x[0-9a-fA-F]+|#[0-9]+|amp|lt|gt|quot|apos|nbsp);"#)
        for m in re.matches(in:text,range:NSRange(location:0,length:s.length)).reversed() {
            let key = s.substring(with:m.range(at:1))
            let known = ["amp":"&","lt":"<","gt":">","quot":"\"","apos":"'","nbsp":" "]
            let scalar: UnicodeScalar? = key.hasPrefix("#x") ? UInt32(key.dropFirst(2),radix:16).flatMap(UnicodeScalar.init) : key.hasPrefix("#") ? UInt32(key.dropFirst()).flatMap(UnicodeScalar.init) : nil
            if let value = known[key] ?? scalar.map(String.init) { s.replaceCharacters(in:m.range,with:value) }
        }
        return s as String
    }
    private static func plain(_ html: String) -> String {
        decode(html.replacingOccurrences(of:#"<br\s*/?>"#,with:" ",options:[.regularExpression,.caseInsensitive])
            .replacingOccurrences(of:token.pattern,with:"",options:.regularExpression))
            .trimmingCharacters(in:.whitespacesAndNewlines)
    }
    private static func safePlain(_ html: String) -> Bool {
        guard !html.contains("<") else { return false }
        // Unrecognized entities are displayed as source and protected from text edits.
        let unknown = html.replacingOccurrences(of:#"&(#x[0-9a-fA-F]+|#[0-9]+|amp|lt|gt|quot|apos|nbsp);"#,with:"",options:.regularExpression)
        return unknown.range(of:#"&[A-Za-z][A-Za-z0-9]+;"#,options:.regularExpression) == nil
    }
    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;")
    }
    init(_ html: String, headingText: String = "Todo") throws {
        let target = headingText.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !target.isEmpty else { throw TodoError.missingHeading }
        let s = html as NSString
        source = s
        guard s.length <= 2_000_000 else { throw TodoError.unsupported }
        let root = Node("root",NSRange(location:0,length:0),parent:nil)
        root.closing = NSRange(location:s.length,length:0)
        var stack = [root]
        var previousEnd = 0
        for m in Self.token.matches(in:html,range:NSRange(location:0,length:s.length)) {
            let gap = s.substring(with:NSRange(location:previousEnd,length:m.range.location-previousEnd))
            guard !gap.contains("<") else { throw TodoError.invalidHTML }
            previousEnd = NSMaxRange(m.range)
            let raw = s.substring(with:m.range)
            if raw.hasPrefix("<!") { continue }
            guard let match = Self.name.firstMatch(in:raw,range:NSRange(location:0,length:(raw as NSString).length)) else { throw TodoError.invalidHTML }
            let tag = (raw as NSString).substring(with:match.range(at:1)).lowercased()
            if raw.hasPrefix("</") {
                guard stack.count > 1, stack.last?.tag == tag else { throw TodoError.invalidHTML }
                stack.removeLast().closing = m.range
            } else {
                guard let parent = stack.last, stack.count < 128 else { throw TodoError.invalidHTML }
                let n = Node(tag,m.range,parent:parent)
                parent.children.append(n)
                if !Self.voids.contains(tag) && !raw.hasSuffix("/>") { stack.append(n) }
            }
        }
        guard stack.count == 1, !s.substring(from:previousEnd).contains("<") else { throw TodoError.invalidHTML }
        func level(_ tag: String) -> Int? {
            guard tag.count == 2, tag.first == "h", let n = Int(tag.dropFirst()), (1...6).contains(n) else { return nil }
            return n
        }
        let headings = root.descendants.filter { level($0.tag) != nil && Self.plain(s.substring(with:$0.inner)).caseInsensitiveCompare(target) == .orderedSame }
        guard let heading = headings.first, let parent = heading.parent, let depth = level(heading.tag) else { throw TodoError.missingHeading }
        guard headings.count == 1, let index = parent.children.firstIndex(where:{$0 === heading}) else { throw TodoError.duplicateHeading }
        var blocks: [Node] = []
        var end = parent.closing.location
        for n in parent.children.dropFirst(index+1) {
            if let l = level(n.tag), l <= depth { end = n.opening.location; break }
            blocks.append(n)
        }
        let section = s.substring(with:NSRange(location:heading.opening.location,length:end-heading.opening.location))
        revision = SHA256.hash(data:Data(section.utf8)).map{String(format:"%02x",$0)}.joined()
        func attr(_ n: Node, _ key: String) -> String? {
            Self.attributes(s.substring(with:n.opening)).first{$0.name == key}?.value
        }
        func classes(_ n: Node) -> [String] { (attr(n,"class") ?? "").split(whereSeparator:{$0.isWhitespace}).map(String.init) }
        let directBlocks = blocks.prefix { level($0.tag) == nil }
        let directEnd = blocks.dropFirst(directBlocks.count).first?.opening.location ?? end
        if let last = directBlocks.last, last.tag == "ul", classes(last).contains("todo-list") {
            additionOffset = last.closing.location
            appendToList = true
        } else {
            additionOffset = directEnd
            appendToList = false
        }
        var found: [Location] = []
        func add(_ text: String, checked: Bool?, check: NSRange?, editable: NSRange?) {
            guard !text.isEmpty || checked != nil else { return }
            found.append(Location(row:TodoRow(id:found.count,text:text,checked:checked,editable:editable != nil),check:check,text:editable))
        }
        func visit(_ node: Node) {
            if node.tag == "label",
               let input = node.children.first(where:{$0.tag == "input" && attr($0,"type")?.lowercased() == "checkbox"}) {
                let spans = node.children.filter { classes($0).contains("todo-list__label__description") }
                let span = spans.count == 1 ? spans[0] : nil
                let text = span.map{Self.plain(s.substring(with:$0.inner))} ?? Self.plain(s.substring(with:node.inner))
                let editable: NSRange? = span.flatMap{ $0.children.isEmpty && Self.safePlain(s.substring(with:$0.inner)) ? $0.inner : nil }
                add(text,checked:attr(input,"checked") != nil,check:input.opening,editable:editable)
                return
            }
            if node.tag == "li", let input = node.children.first(where:{$0.tag == "input" && attr($0,"type")?.lowercased() == "checkbox"}) {
                // Generic HTML checklist: support toggling, not text replacement.
                add(Self.plain(s.substring(with:node.inner)),checked:attr(input,"checked") != nil,check:input.opening,editable:nil)
                node.children.filter { $0.tag == "ul" || $0.tag == "ol" }.forEach(visit)
                return
            }
            if ["ul","ol","li","div","section","blockquote"].contains(node.tag) {
                if node.tag == "li" && node.children.allSatisfy({!["label","ul","ol","p","div"].contains($0.tag)}) {
                    add(Self.plain(s.substring(with:node.inner)),checked:nil,check:nil,editable:node.children.isEmpty && Self.safePlain(s.substring(with:node.inner)) ? node.inner:nil)
                } else { node.children.forEach(visit) }
                return
            }
            if node.tag == "p" || level(node.tag) != nil {
                add(Self.plain(s.substring(with:node.inner)),checked:nil,check:nil,editable:node.tag == "p" && node.children.isEmpty && Self.safePlain(s.substring(with:node.inner)) ? node.inner:nil)
            }
        }
        blocks.forEach(visit)
        locations = found
    }
    func applying(checks: [Int:Bool] = [:], texts: [Int:String] = [:], additions: [String] = []) throws -> String {
        var patches: [(NSRange,String)] = []
        for (id,value) in checks {
            guard let loc = locations.first(where:{$0.row.id == id}), let range = loc.check else { throw TodoError.unsupported }
            if loc.row.checked == value { continue }
            let tag = source.substring(with:range)
            let mutable = NSMutableString(string:tag)
            let attrs = Self.attributes(tag).filter{$0.name == "checked"}
            for a in attrs.reversed() { mutable.deleteCharacters(in:a.range) }
            if value {
                let offset = (mutable as String).hasSuffix("/>") ? mutable.length-2 : mutable.length-1
                mutable.insert(" checked=\"checked\"",at:offset)
            }
            patches.append((range,mutable as String))
        }
        for (id,value) in texts {
            guard let loc = locations.first(where:{$0.row.id == id}), let range = loc.text,
                  !value.contains("\n"), !value.contains("\r"), value.count <= 3000 else { throw TodoError.unsupported }
            if loc.row.text != value { patches.append((range,Self.escape(value))) }
        }
        if !additions.isEmpty {
            guard additions.count <= 50 else { throw TodoError.unsupported }
            let clean = additions.map { $0.trimmingCharacters(in:.whitespacesAndNewlines) }
            guard clean.allSatisfy({ !$0.isEmpty && !$0.contains(where:{$0.isNewline}) && $0.count <= 3000 }) else { throw TodoError.unsupported }
            let items = clean.map { item in
                "<li><label class=\"todo-list__label\"><input type=\"checkbox\" disabled=\"disabled\"><span class=\"todo-list__label__description\">" + Self.escape(item) + "</span></label></li>"
            }.joined()
            let fragment = appendToList ? items : "<ul class=\"todo-list\">" + items + "</ul>"
            patches.append((NSRange(location:additionOffset,length:0),fragment))
        }
        let sorted = patches.sorted{$0.0.location > $1.0.location}
        let result = NSMutableString(string:source as String)
        var boundary = source.length
        for (range,value) in sorted {
            guard NSMaxRange(range) <= boundary else { throw TodoError.unsupported }
            result.replaceCharacters(in:range,with:value)
            boundary = range.location
        }
        return result as String
    }
}
