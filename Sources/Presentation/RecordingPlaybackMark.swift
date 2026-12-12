import Foundation

/// 録画の一覧で、いま再生している録画に出す印（2026-11-27）。
///
/// 行の右端の印の枠に出す。順は 削除の途中 → 保護の途中 → **再生中** → 未再生の丸（再生を始めた直後の未再生の丸より、再生の印を先にする）。
/// 閉じたまとめの行にも、中の録画を再生していれば同じ印を出す（棒は出さない）
public enum RecordingPlaybackMark: Sendable, Equatable {
    /// 再生している（始めている途中・データを待っている間も含む）
    case playing
    /// 止めている
    case paused

    /// 再生の状態からの印。何も再生していない・終わった・失敗したなら nil
    public init?(_ state: PlaybackState) {
        switch state {
        case .starting, .playing, .waiting: self = .playing
        case .paused: self = .paused
        case .idle, .ended, .failed: return nil
        }
    }

    /// 読み上げとヘルプ（Mac）の名前
    public var label: String {
        switch self {
        case .playing: "再生中"
        case .paused: "一時停止中"
        }
    }
}

/// いま再生している録画と、その印（一覧の行とまとめの行に渡す小さな値）
public struct RecordingPlaybackStatus: Sendable, Equatable {
    /// 再生している録画の ID（一覧の ID）
    public let titleID: String
    public let mark: RecordingPlaybackMark

    public init(titleID: String, mark: RecordingPlaybackMark) {
        self.titleID = titleID
        self.mark = mark
    }

    /// この録画の行に出す印（再生している録画でなければ nil）
    public func mark(forTitle id: String) -> RecordingPlaybackMark? {
        id == titleID ? mark : nil
    }

    /// まとめの行に出す印（閉じたまとめの中に再生している録画があれば。開いていれば中の行に出すので nil）
    public func mark(forGroupWith titleIDs: [String], isExpanded: Bool) -> RecordingPlaybackMark? {
        !isExpanded && titleIDs.contains(titleID) ? mark : nil
    }
}

/// 進み具合の棒と残りの秒（再生している行と、途中まで見た録画の行・詳細で共通）
public enum RecordingPlaybackProgress {
    /// 棒の値（0〜長さに丸める）と残りの秒（長さから棒の値を引いて丸める）。位置か長さが分からなければ nil
    public static func values(position: Double?, duration: Double?) -> (value: Double, total: Double, remaining: Int)? {
        guard let position, let duration, duration > 0 else { return nil }
        let value = min(max(position, 0), duration)
        return (value, duration, max(0, Int((duration - value).rounded())))
    }
}
