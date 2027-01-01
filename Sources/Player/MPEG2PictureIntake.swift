import Foundation

/// MPEG-2 の PES を受けて、復号に回すピクチャを決めるまでの前半（VideoToolbox 版と FFmpeg 版で共通。
/// 前は 2 つの復号器に同じ手順の写しがあった。2026-12-12 にまとめた）。
///
/// 手順：見出しを読む → シーケンスが変わったら呼ぶ側が復号器を作り直す（`begin`）→ ピクチャの形を数える → 回すかを決める
struct MPEG2PictureIntake {
    /// 今のシーケンス（大きさ・アスペクト比）
    private(set) var sequence: MPEG2Sequence?
    /// どのピクチャを回すか
    private(set) var gate = MPEG2PictureGate()
    /// ピクチャの形の数（診断用。復号のスレッドの外から `takeSummary` で読むので鍵の下で）
    private let census = MPEG2PictureCensusRecorder()

    /// 読んだ PES のシーケンスが今と違えば、その新しいシーケンス（呼ぶ側が作り直してから `begin` を呼ぶ）
    func changedSequence(in scanned: MPEG2Parser.Scanned) -> MPEG2Sequence? {
        guard let newSequence = scanned.sequence, newSequence != sequence else { return nil }
        return newSequence
    }

    /// 新しいシーケンスで始める（最初の I から）
    mutating func begin(_ newSequence: MPEG2Sequence) {
        sequence = newSequence
        gate.restart()
    }

    /// 今のシーケンスを忘れる（復号器が使えなくなったとき）。同じシーケンスでも次のヘッダで作り直させ、それまでのピクチャは回さない
    mutating func forgetSequence() {
        sequence = nil
    }

    /// 最初の I から始め直す（選局し直した・出しきったとき）
    mutating func restart() {
        gate.restart()
    }

    /// 形を数え、回すピクチャならそのピクチャと今のシーケンスを返す
    mutating func admit(_ scanned: MPEG2Parser.Scanned, damaged: Bool) -> (picture: MPEG2PictureInfo, sequence: MPEG2Sequence)? {
        if let picture = scanned.picture { census.count(picture, pictureCount: scanned.pictureCount) }
        guard let picture = scanned.picture, let sequence,
              gate.admit(picture, hasSequenceHeader: scanned.sequence != nil, damaged: damaged) else { return nil }
        return (picture, sequence)
    }

    /// これまでに数えたピクチャの形を 1 行にして、数え直す（何も数えていなければ nil）
    func takeSummary(decodeErrors: Int) -> String? {
        census.take(decodeErrors: decodeErrors)
    }
}

/// ピクチャの形の数を鍵の下で持つ（数えるのは復号のスレッド、読み出すのは再生を止めたとき）
final class MPEG2PictureCensusRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var census = MPEG2PictureCensus()

    func count(_ picture: MPEG2PictureInfo, pictureCount: Int) {
        lock.withLock { census.count(picture, pictureCount: pictureCount) }
    }

    func take(decodeErrors: Int) -> String? {
        lock.withLock {
            defer { census = MPEG2PictureCensus() }
            return census.summary(decodeErrors: decodeErrors)
        }
    }
}
