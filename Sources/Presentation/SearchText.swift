import Foundation

/// 利用者が打った語で探す決まり（番組の検索と録画の絞り込みで共通。2026-12-12 にまとめた）
public enum SearchText {
    /// 比べやすい形（大文字と小文字・全角と半角をそろえる）
    public static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .widthInsensitive], locale: nil)
    }

    /// 打った語を比べやすい形にしたもの（前後の空白を除く。空なら nil = 絞り込まない）
    public static func word(_ query: String) -> String? {
        let word = fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        return word.isEmpty ? nil : word
    }

    /// `text` が `word`（`word(_:)` で作ったもの）を含むか
    public static func contains(_ text: String, word: String) -> Bool {
        fold(text).range(of: word, options: .literal) != nil
    }
}
