import Foundation
import Testing

// 録画の読み手が、先読みが溜まって待つときに見に行く間隔（2026-11-21）。一時停止中だけ間を空ける
struct RecordingPollIntervalTests {
    @Test("再生中は 20 ms、一時停止中は 100 ms")
    func intervalFollowsPause() {
        #expect(RecordingPlayback.pollInterval(isPaused: false) == .milliseconds(20))
        #expect(RecordingPlayback.pollInterval(isPaused: true) == .milliseconds(100))
    }

    @Test("一時停止中の間隔は、最も速い再生でも復号済みの映像の半分より短い（戻した直後に絵が尽きない）")
    func pausedIntervalFitsDecodeAhead() throws {
        let fastest = try #require(PlaybackRatePolicy.rates.max())
        let interval = RecordingPlayback.pausedPollInterval
        let ticks = Double(interval.components.seconds) * 90_000 + Double(interval.components.attoseconds) / 1e18 * 90_000
        #expect(ticks * fastest <= Double(PlaybackTiming.videoDecodeAhead) / 2)
    }
}

// 先読みの量をどこまでで数えるか
struct ReceivedEndTests {
    private let second = MPEGClock.ticksPerSecond

    @Test("ふつうは映像と音声の早いほう。片方しか無ければそれ、どちらも無ければ無し")
    func usesEarlier() {
        #expect(RecordingPlayback.receivedEnd(audio: 10 * second, video: 11 * second) == 10 * second)
        #expect(RecordingPlayback.receivedEnd(audio: 12 * second, video: 11 * second) == 11 * second)
        #expect(RecordingPlayback.receivedEnd(audio: 10 * second, video: nil) == 10 * second)
        #expect(RecordingPlayback.receivedEnd(audio: nil, video: 11 * second) == 11 * second)
        #expect(RecordingPlayback.receivedEnd(audio: nil, video: nil) == nil)
    }

    @Test("片方だけが途切れたら、続いているほうで数える（待ちから戻り、読む側も止まる）")
    func ignoresStoppedTrack() {
        let stopped = 10 * second
        let limit = RecordingPlayback.trackLagLimit
        #expect(RecordingPlayback.receivedEnd(audio: stopped, video: stopped + limit) == stopped)
        #expect(RecordingPlayback.receivedEnd(audio: stopped, video: stopped + limit + 1) == stopped + limit + 1)
        #expect(RecordingPlayback.receivedEnd(audio: stopped + limit + 1, video: stopped) == stopped + limit + 1)
        // 途切れた所で待っていても、切り替わった時点の先読みは再開の線を超え、読む側の止まる線も超える
        #expect(limit >= PlaybackTimingPolicy.resumeAbove)
        #expect(limit >= RecordingPlayback.targetAhead)
    }
}
