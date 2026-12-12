import CoreMedia

/// MPEG の時計（PTS・DTS・PCR の 90 kHz）と、秒・ミリ秒・CMTime の換算。
/// 前は 90_000 と 90 が 20 か所ほどに直書きされていた（2026-12-12 にここへ集めた）。
/// 秒からの換算は四捨五入にそろえる（秒に直した値はわずかに下へずれることがあり、切り捨てると 1 刻み小さくなるため。
/// 前は統計の遅れ・音声の溜まり具合の 3 か所だけ切り捨てだった。2026-12-12 にそろえた）
enum MPEGClock {
    /// 1 秒の刻みの数
    static let ticksPerSecond: Int64 = 90_000
    /// 1 ミリ秒の刻みの数
    static let ticksPerMillisecond = 90.0

    /// 秒 → 刻み（四捨五入）
    static func ticks(rounding seconds: Double) -> Int64 { Int64((seconds * Double(ticksPerSecond)).rounded()) }
    /// 刻み → 秒
    static func seconds(_ ticks: Int64) -> Double { Double(ticks) / Double(ticksPerSecond) }
    /// 刻み → ミリ秒
    static func milliseconds(_ ticks: Int64) -> Double { Double(ticks) / ticksPerMillisecond }
    /// 刻み → マイクロ秒（整数の割り算）
    static func microseconds(_ ticks: Int64) -> Int64 { ticks * 1_000_000 / ticksPerSecond }
    /// 刻み → CMTime（時間の単位は 90 kHz のまま）
    static func time(_ ticks: Int64) -> CMTime { CMTime(value: ticks, timescale: CMTimeScale(ticksPerSecond)) }
}
