import Foundation

/// 資格情報の取り込みで、利用者が選んだファイルを読む。
///
/// - ファイル App・iCloud Drive・ほかのアプリが提供する場所のファイルは、提供元と調整して読む（`NSFileCoordinator`）。
///   調整すると、端末にまだ落ちていない iCloud Drive のファイルも読む前に落としてくる（調整せずに読むと読めないことがある）
/// - 落としてくるのを待つことがあるので、画面のスレッドの外で読む
/// - 中身・パスは返す値の外へ出さない（ログに書くのは段と誤りの分類・コードだけ）
public enum CredentialFileReader {
    /// 1 つのファイルを読んだ結果
    public enum Outcome: Sendable {
        case read(Data)
        /// 読めなかった。`stage` はどこで、`reason` は誤りの分類とコード（パスは入れない）
        case failed(stage: Stage, reason: String)

        public var data: Data? {
            if case .read(let data) = self { return data }
            return nil
        }
    }

    /// 読めなかった段
    public enum Stage: String, Sendable {
        /// 提供元との調整（`NSFileCoordinator`）
        case coordination = "提供元との調整"
        /// 中身を読む
        case reading = "読み込み"
    }

    /// 選んだファイルを順に読む（画面のスレッドの外で）
    public static func read(_ urls: [URL]) async -> [Outcome] {
        await Task.detached { urls.map(readOne) }.value
    }

    /// 1 つのファイルを、提供元と調整して読む
    static func readOne(_ url: URL) -> Outcome {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var coordinationError: NSError?
        var outcome: Outcome?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordinationError) { readableURL in
            do {
                outcome = .read(try Data(contentsOf: readableURL))
            } catch {
                outcome = .failed(stage: .reading, reason: summary(error))
            }
        }
        if let outcome { return outcome }
        return .failed(stage: .coordination, reason: coordinationError.map(summary) ?? "不明")
    }

    /// 誤りの要約（ドメインとコードだけ。説明の文にはパスが入りうるので出さない）
    public static func summary(_ error: any Error) -> String {
        let error = error as NSError
        return "\(error.domain) \(error.code)"
    }
}
