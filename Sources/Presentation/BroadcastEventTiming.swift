import Foundation

// 番組の時刻の決まり（番組表・番組の検索・ライブの局の一覧・録画の停止で共通）

extension BroadcastEvent {
    /// 放送中か：始まっていて、まだ終わっていない。開始か終わりの時刻が分からない番組は放送中としない
    /// （番組表で「時間未定」の番組。2026-12-12 に、5 か所の写しをこれにまとめた）
    public func isOnAir(at now: Date) -> Bool {
        guard let start, let end else { return false }
        return start <= now && now < end
    }
}
