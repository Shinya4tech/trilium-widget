import Foundation

func check(_ condition: @autoclosure () -> Bool, _ message:String) {
    if !condition() { fatalError(message) }
}
let before = """
<p>日記の本文 &amp; 記号</p><h2><strong>Todo</strong></h2>
<ul class="todo-list"><li><label class="todo-list__label"><input type="checkbox" disabled="disabled"><span class="todo-list__label__description">数学 &amp; 英語</span></label></li><li><label class="todo-list__label"><input type="checkbox" checked="checked" disabled="disabled"><span class="todo-list__label__description"><strong>太字</strong></span></label></li></ul>
<p>メモ</p><h2>Notes</h2><p>保持</p>
"""
let doc = try TodoHTML(before)
check(doc.rows.count == 3,"extract")
check(doc.rows[0].text == "数学 & 英語","decode")
check(doc.rows[0].checked == false,"unchecked")
check(doc.rows[1].checked == true && !doc.rows[1].editable,"rich text protected")
let after = try doc.applying(checks:[0:true,1:false],texts:[0:"物理 <A> & B",2:"新しいメモ"])
let revised = try TodoHTML(after)
check(revised.rows[0].checked == true && revised.rows[1].checked == false,"toggle")
check(revised.rows[0].text == "物理 <A> & B","escaped")
check(revised.rows[2].text == "新しいメモ","paragraph edit")
check(after.hasPrefix("<p>日記の本文 &amp; 記号</p>"),"preserve before")
check(after.hasSuffix("<h2>Notes</h2><p>保持</p>"),"preserve after")
check(after.contains("<strong>太字</strong>"),"preserve markup")
check(!after.contains("<A>"),"HTML injection")
check(doc.revision != revised.revision,"conflict digest")
let outsideChanged = try TodoHTML(before.replacingOccurrences(of:"保持",with:"外部変更"))
check(doc.revision == outsideChanged.revision,"outside changes not conflicts")
do { _ = try doc.applying(texts:[1:"上書き"]); fatalError("rich text must reject") } catch TodoError.unsupported {}
do { _ = try TodoHTML("<h2>Todo</h2><h2>Todo</h2>"); fatalError("duplicate heading must reject") } catch TodoError.duplicateHeading {}
do { _ = try TodoHTML("<h2>Other</h2>"); fatalError("missing heading must reject") } catch TodoError.missingHeading {}
do { _ = try TodoHTML("<h2>Todo</h2><p>unclosed"); fatalError("unsafe HTML must reject") } catch TodoError.invalidHTML {}
print("TodoHTML tests passed")

// v0.2: custom headings and escaped insertions.
let custom = "<h2>今日の計画</h2><p>メモ</p><h3>詳細</h3><p>触らない</p><h2>日記</h2><p>別の段落</p>"
let customDoc = try TodoHTML(custom,headingText:"今日の計画")
let added = try customDoc.applying(additions:["数学 <A> & B","英語"])
let reparsed = try TodoHTML(added,headingText:"今日の計画")
check(reparsed.rows.filter { $0.checked == false }.count == 2,"addition count")
check(reparsed.rows.contains { $0.text == "数学 <A> & B" },"added text escaped")
check(added.contains("</ul><h3>詳細</h3><p>触らない</p>"),"insert before subsection")
check(added.hasSuffix("<h2>日記</h2><p>別の段落</p>"),"addition preserves next section")
let existing = "<h2>Todo</h2><ul class=\"todo-list\"><li><label class=\"todo-list__label\"><input type=\"checkbox\" disabled=\"disabled\"><span class=\"todo-list__label__description\">既存</span></label></li></ul><h2>Notes</h2>"
let existingDoc = try TodoHTML(existing)
let combined = try existingDoc.applying(checks:[0:true],texts:[0:"変更"],additions:["追加"])
let combinedDoc = try TodoHTML(combined)
check(combinedDoc.rows.count == 2 && combinedDoc.rows[0].checked == true && combinedDoc.rows[1].checked == false,"combined mutation")
check(combined.components(separatedBy:"<ul class=\"todo-list\">").count == 2,"append to existing list")
do { _ = try customDoc.applying(additions:[" "]); fatalError("empty additions must reject") } catch TodoError.unsupported {}
do { _ = try TodoHTML(custom,headingText:"Todo"); fatalError("custom heading must match") } catch TodoError.missingHeading {}

// Month aggregation: month/week notes excluded; direct children mapped to the day;
// inherited date labels must not turn unrelated children into day notes.
let notesJSON = """
[
 {"noteId":"day01","title":"Day 1","type":"text","attributes":[{"name":"dateNote","value":"2026-12-01","type":"label","noteId":"day01"},{"name":"color","value":"#FF0000","type":"label","noteId":"day01"}],"parentNoteIds":["month"],"childNoteIds":["event"]},
 {"noteId":"event","title":"Event","attributes":[{"name":"dateNote","value":"2026-12-01","type":"label","noteId":"day01"},{"name":"color","value":"blue","type":"label","noteId":"event"}],"parentNoteIds":["day01"],"childNoteIds":["nested"]},
 {"noteId":"nested","title":"Nested","attributes":[],"parentNoteIds":["event"]},
 {"noteId":"month","title":"Month","attributes":[{"name":"dateNote","value":"2026-12","type":"label","noteId":"month"}]},
 {"noteId":"other","title":"Other month","attributes":[{"name":"dateNote","value":"2026-11-30","type":"label","noteId":"other"}]}
]
"""
let notes = try JSONDecoder().decode([JournalNote].self,from:Data(notesJSON.utf8))
let month = JournalMonth.build(month:"2026-12",notes:notes)
check(month.days.count == 1,"only existing day notes")
check(month.days[0].notes.map(\.id) == ["day01","event"],"only direct children")
check(month.days[0].notes.map(\.color) == ["#FF0000","blue"],"calendar colors preserved")
var calendar = Calendar(identifier:.gregorian)
calendar.timeZone = TimeZone(identifier:"Asia/Tokyo")!
let leap = calendar.date(from:DateComponents(year:2024,month:2,day:10))!
let grid = MonthGrid(date:leap,language:.japanese,timeZone:calendar.timeZone)
check(grid.values.count == 42 && grid.values.compactMap{$0}.count == 29,"leap month grid")
check(grid.key(9) == "2024-02-09","ISO day key")
check(UILanguage.english.text("日本語","English") == "English","English language selection")
print("v0.2 parser, addition, calendar and localization tests passed")
