import Foundation

// 手元に保存するファイルの置き場（登録・番組表・録画の一覧と視聴の状態）。
// 前は 3 か所がそれぞれフォルダーの名前を書いていた（2026-12-12 にここへ集めた）。
// 番組表の保存（EPGStore）は mirne と共通の部品なので、mirne へ写すときはフォルダーの名前を mirne の値に読み替える

/// 手元のファイルの置き場
enum AppFiles {
    /// Application Support の中のフォルダーの名前
    static let folderName = "mirne-mobile"

    /// `~/Library/Application Support/mirne-mobile/<name>`。フォルダーは作らない（書くときに書く側が作る）
    static func url(_ name: String) -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent(folderName, isDirectory: true).appendingPathComponent(name)
    }
}
