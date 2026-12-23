import Foundation

enum UILanguage: String, Codable, CaseIterable, Identifiable {
    case system, japanese, english
    var id: String { rawValue }
    var isJapanese: Bool {
        self == .japanese || (self == .system && Locale.preferredLanguages.first?.hasPrefix("ja") == true)
    }
    var locale: Locale { Locale(identifier:isJapanese ? "ja_JP" : "en_US") }
    func text(_ ja: String, _ en: String) -> String { isJapanese ? ja : en }
}

extension TodoError {
    func message(_ language: UILanguage) -> String {
        switch self {
        case .invalidHTML: return language.text("HTMLを安全に解析できません。Triliumで開いてください。","Could not safely parse HTML. Open in Trilium.")
        case .missingHeading: return language.text("設定した見出しが今日のノートにありません。","The configured heading is missing in today's note.")
        case .duplicateHeading: return language.text("同じ見出しが複数あり、編集できません。","Multiple matching headings; editing is disabled.")
        case .unsupported: return language.text("この項目は安全に編集できません。","This item cannot be safely edited.")
        case .conflict: return language.text("Trilium側で変更されました。更新して再試行してください。","Trilium changed. Refresh and try again.")
        case .setup: return language.text("アプリで接続設定を完了してください。","Configure the connection in the app.")
        case .busy: return language.text("同期中です。少し待って再試行してください。","Sync in progress. Try again shortly.")
        case .response(let code): return language.text("接続エラー (HTTP \(code))","Connection error (HTTP \(code))")
        case .invalidURL: return language.text("HTTPS URL、トークン、見出しを確認してください。","Check the HTTPS URL, token and heading.")
        case .noCache: return language.text("今日のデータがまだありません。","Today's data is not available yet.")
        }
    }
}
func localizedError(_ error: Error, _ language: UILanguage) -> String {
    if let error = error as? TodoError { return error.message(language) }
    if let error = error as? URLError {
        return language.text("通信エラー (\(error.code.rawValue))","Network error (\(error.code.rawValue))")
    }
    return language.text("同期に失敗しました。再試行してください。","Sync failed. Please try again.")
}
