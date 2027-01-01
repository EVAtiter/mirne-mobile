import Foundation

/// MPEG-2 の frame_rate_code。描画（1 フレームの長さ）と、H.264 の SPS を MPEG-2 の言葉に写すとき（フレームレート）で同じ表を使う
/// （前は 2 つの表があった。2026-12-12 にまとめた）
enum MPEG2FrameRate {
    /// frame_rate_code → フレームレートと、1 フレームの長さ（90 kHz）
    static let table: [(code: UInt8, rate: Double, duration90k: Int64)] = [
        (1, 24000.0 / 1001, 3754),   // 23.976
        (2, 24, 3750),
        (3, 25, 3600),
        (4, 30000.0 / 1001, 3003),   // 29.97（地上デジタル放送）
        (5, 30, 3000),
        (6, 50, 1800),
        (7, 60000.0 / 1001, 1502),   // 59.94
        (8, 60, 1500),
    ]
    /// 分からないときの frame_rate_code（29.97。日本の放送）
    static let defaultCode: UInt8 = 4
    private static let defaultDuration90k: Int64 = 3003

    /// 1 フレームの長さ（90 kHz）。表に無い符号は 29.97 の長さ
    static func frameDuration90k(code: UInt8) -> Int64 {
        table.first { $0.code == code }?.duration90k ?? defaultDuration90k
    }

    /// 1 フィールドの長さ（90 kHz。フレームの半分。インターレースの前半・後半の境目）
    static func fieldDuration90k(code: UInt8) -> Int64 {
        frameDuration90k(code: code) / 2
    }

    /// フレームの頭から `elapsed` 経ったところが、後半のフィールドか
    static func isSecondField(elapsed: Int64, code: UInt8) -> Bool {
        elapsed >= fieldDuration90k(code: code)
    }
}
