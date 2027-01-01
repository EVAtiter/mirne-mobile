import Foundation

// 番組の時刻の決まり（番組表・番組の検索・ライブの局の一覧・録画の停止で共通）

extension BroadcastEvent {
    /// 放送中か：始まっていて、まだ終わっていない。開始か終わりの時刻が分からない番組は放送中としない
    /// （番組表で「時間未定」の番組。2026-12-12 に、5 か所の写しをこれにまとめた）
    public func isOnAir(at now: Date) -> Bool {
        guard let start, let end else { return false }
        return start <= now && now < end
    }

    /// 終わったか。終わりの時刻が分からない番組は終わっていないとする（番組表で終わった番組の見た目にしない）
    public func hasEnded(at now: Date) -> Bool {
        guard let end else { return false }
        return end <= now
    }

    /// 予約できるか（放送中かこれから）。終わりの時刻が分からない番組は予約できない
    public func isReservable(at now: Date) -> Bool {
        guard let end else { return false }
        return end > now
    }

    /// 放送中かこれからか（番組の検索に出すか）。終わりの時刻が分からない番組は、始まりが今より後のときだけ
    public func isOnAirOrUpcoming(at now: Date) -> Bool {
        if let end { return end > now }
        if let start { return start > now }
        return false
    }
}
