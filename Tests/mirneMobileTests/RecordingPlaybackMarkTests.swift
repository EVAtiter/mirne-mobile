import Foundation
import Testing

// 録画の一覧の再生中の印と、再生している行の棒。

@Suite("録画の一覧の再生中の印")
struct RecordingPlaybackMarkTests {
    @Test("再生の状態から印：始めている途中・再生・待ちは再生中、一時停止は一時停止、何もしていない・終わった・失敗は無し")
    func markFromState() {
        #expect(RecordingPlaybackMark(.starting(.request)) == .playing)
        #expect(RecordingPlaybackMark(.playing) == .playing)
        #expect(RecordingPlaybackMark(.waiting) == .playing)
        #expect(RecordingPlaybackMark(.paused) == .paused)
        #expect(RecordingPlaybackMark(.idle) == nil)
        #expect(RecordingPlaybackMark(.ended) == nil)
        #expect(RecordingPlaybackMark(.failed(ErrorPresentation(title: "t", message: "m"), .request)) == nil)
        #expect(RecordingPlaybackMark.playing.label == "再生中" && RecordingPlaybackMark.paused.label == "一時停止中")
    }

    @Test("行とまとめの行：再生している録画の行だけ。まとめの行は閉じていて中に再生している録画があるときだけ")
    func rowsAndGroups() {
        let status = RecordingPlaybackStatus(titleID: "b", mark: .paused)
        #expect(status.mark(forTitle: "b") == .paused)
        #expect(status.mark(forTitle: "a") == nil)
        #expect(status.mark(forGroupWith: ["a", "b"], isExpanded: false) == .paused)
        #expect(status.mark(forGroupWith: ["a", "b"], isExpanded: true) == nil)
        #expect(status.mark(forGroupWith: ["a", "c"], isExpanded: false) == nil)
    }

    @Test("棒の値は 0〜長さに丸め、残りは秒に丸める。位置か長さが分からない・長さが 0 なら無し")
    func progressValues() throws {
        let middle = try #require(RecordingPlaybackProgress.values(position: 600.4, duration: 1800))
        #expect(middle.value == 600.4 && middle.total == 1800 && middle.remaining == 1200)
        let over = try #require(RecordingPlaybackProgress.values(position: 1900, duration: 1800))
        #expect(over.value == 1800 && over.remaining == 0)
        let before = try #require(RecordingPlaybackProgress.values(position: -3, duration: 1800))
        #expect(before.value == 0 && before.remaining == 1800)
        #expect(RecordingPlaybackProgress.values(position: nil, duration: 1800) == nil)
        #expect(RecordingPlaybackProgress.values(position: 10, duration: nil) == nil)
        #expect(RecordingPlaybackProgress.values(position: 10, duration: 0) == nil)
    }
}
