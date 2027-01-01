import Foundation
import os

// 描画の計測：映像と音声のずれ・描いてから画面に出るまでの遅れ

/// 映像が実際に画面に出た時刻と、そのフィールドの表示時刻（PTS）の差を集める（A/V のずれの計測）。
///
/// 差 = 画面に出た瞬間の時計（音声と同じ AVSampleBufferRenderSynchronizer の時刻）− フィールドの PTS。
/// 正なら映像が音声より遅れて出ている。音声は synchronizer が出力の遅延を見込んで時計どおりに鳴らす前提。
public final class AVSyncRecorder: @unchecked Sendable {
    /// 再生開始直後の不安定な分を数えない回数（約 1 秒）
    static let warmUpSamples = 60
    /// 保持する上限（それを超えたら古いものを捨てる）
    static let capacity = 20_000

    private let lock = NSLock()
    /// 直近 `capacity` 件のずれ。上限に達したら、古いものの位置（`oldest`）へ上書きする輪の形
    /// （前は末尾に足して先頭を消していたので、上限に達した後は 1 件ごとに 2 万件を詰め直していた。2026-11-21）。
    /// 要約は並べ替えて使うので、並びの順は問わない
    private var samples: [Double] = []
    private var oldest = 0
    private var seen = 0
    /// 画面に出なかった（presentedTime が 0）描画
    private(set) var notPresented = 0
    /// 時計を動かし始めてから最初に画面に出た時刻（時計の張り直しの回数と、CACurrentMediaTime の秒）。再生開始の計測に使う
    private var firstPresented: (epoch: Int, host: Double)?

    /// 画面に出た描画を知らせる。時計を張り直してから最初のものだけを覚える
    func markPresented(epoch: Int, host: Double) {
        lock.lock()
        defer { lock.unlock() }
        if firstPresented?.epoch != epoch { firstPresented = (epoch, host) }
    }

    /// 時計の張り直しの回数が `epoch` のときに、最初に画面に出た時刻（CACurrentMediaTime の秒）。まだなら nil
    public func firstPresentedHost(inEpoch epoch: Int) -> Double? {
        lock.lock()
        defer { lock.unlock() }
        guard let firstPresented, firstPresented.epoch == epoch else { return nil }
        return firstPresented.host
    }

    func record(milliseconds: Double?) {
        lock.lock()
        defer { lock.unlock() }
        guard let milliseconds else {
            notPresented += 1
            return
        }
        seen += 1
        guard seen > Self.warmUpSamples else { return }
        if samples.count < Self.capacity {
            samples.append(milliseconds)
        } else {
            samples[oldest] = milliseconds
            oldest = (oldest + 1) % Self.capacity
        }
    }

    /// ずれの記録を空にする（最初に画面に出た時刻は残す。再生開始の計測は時計の張り直しの回数で見分ける）
    public func reset() {
        lock.lock()
        defer { lock.unlock() }
        samples.removeAll()
        oldest = 0
        seen = 0
        notPresented = 0
    }

    /// 5・50・95 パーセンタイルと最小・最大（ミリ秒）
    public var summary: (count: Int, p5: Double, p50: Double, p95: Double, minimum: Double, maximum: Double)? {
        lock.lock()
        let sorted = samples.sorted()
        lock.unlock()
        guard !sorted.isEmpty else { return nil }
        func percentile(_ p: Double) -> Double { sorted[min(sorted.count - 1, Int(Double(sorted.count) * p))] }
        return (sorted.count, percentile(0.05), percentile(0.5), percentile(0.95), sorted.first!, sorted.last!)
    }
}

/// 描いてから画面に出るまでの遅れ（90 kHz）を、画面に出た時刻から測って平均する。
final class PresentationDelayEstimator: @unchecked Sendable {
    /// 指数移動平均の重み（新しい値の割合）
    static let smoothing = 0.1
    /// これより大きい値は外れ値として捨てる（90 kHz。0.5 秒）
    static let outlierLimit: Int64 = MPEGClock.ticks(rounding: 0.5)

    private let lock = NSLock()
    private var average = Double(PlaybackTiming.initialPresentationDelay)

    var value: Int64 {
        lock.lock()
        defer { lock.unlock() }
        return Int64(average.rounded())
    }

    func update(_ measured: Int64) {
        // 0 以下は数えない：一時停止で時計が止まると「画面に出た時刻 − 描いた時刻」がちょうど 0 になり、
        // 見込みが 0 へ寄って、時計より少し先のフレームしか無いときに出すフレームが無くなり黒くなった
        // （mirne mobile で足した。mirne は一時停止が無い。2026-11-19）
        guard measured > 0, measured < Self.outlierLimit else { return }
        lock.lock()
        average += (Double(measured) - average) * Self.smoothing
        lock.unlock()
    }

    func reset() {
        lock.lock()
        average = Double(PlaybackTiming.initialPresentationDelay)
        lock.unlock()
    }
}
