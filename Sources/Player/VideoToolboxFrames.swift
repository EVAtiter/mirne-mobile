import CoreMedia
import CoreVideo
import Foundation
import VideoToolbox

// VideoToolbox で復号する復号器（MPEG-2・H.264）に共通の部品。
// 前は 2 つの復号器がそれぞれ同じ番号の表・試料の作り方・画素の形の指定を持っていた（2026-12-12 にここへ集めた）。

/// 復号に出したフレームのメタデータ（復号の仕組みによらず共通。FFmpeg 版も使う）
struct PendingFrame {
    let pts: Int64
    let sequence: MPEG2Sequence
    let picture: MPEG2PictureInfo
}

/// 復号に出したフレームの番号の表。復号器には番号だけを渡し、コールバックで引き当てる
/// （同期的に失敗したときにコールバックが呼ばれるかどうかに依存しないため）
final class PendingFrameTable: @unchecked Sendable {
    private let lock = NSLock()
    private var pending: [Int: PendingFrame] = [:]
    private var nextToken = 1

    /// 表に足して番号を返す
    func register(_ frame: PendingFrame) -> Int {
        lock.withLock {
            let token = nextToken
            nextToken += 1
            pending[token] = frame
            return token
        }
    }

    /// 番号のフレームを表から外して返す（もう外れていれば nil）
    func take(_ token: Int) -> PendingFrame? {
        lock.withLock { pending.removeValue(forKey: token) }
    }
}

/// 復号の失敗の数（復号のコールバックは別のスレッドから呼ばれるので、鍵の下で数える）
final class DecodeErrorCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var value: Int { lock.withLock { count } }

    func increment() {
        lock.withLock { count += 1 }
    }
}

/// VideoToolbox に渡す試料と、受け取る画素の形
enum VideoToolboxSample {
    /// 欲しい画素形式: 4:2:0・2 平面・ビデオレンジ（Metal でそのまま読める）
    static let pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange

    /// 復号のセッションに頼む出力の画素の属性
    static var imageBufferAttributes: CFDictionary {
        [
            kCVPixelBufferPixelFormatTypeKey as String: pixelFormat,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
        ] as CFDictionary
    }

    /// 1 つのサンプルを作る（時刻は 90 kHz）。作れなければ nil
    static func make(_ data: Data, pts: Int64, dts: Int64?, format: CMVideoFormatDescription) -> CMSampleBuffer? {
        var block: CMBlockBuffer?
        let length = data.count
        CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: length, blockAllocator: nil,
                                           customBlockSource: nil, offsetToData: 0, dataLength: length,
                                           flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
        guard let block else { return nil }
        data.withUnsafeBytes {
            _ = CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: length)
        }
        var timing = CMSampleTimingInfo(duration: .invalid,
                                        presentationTimeStamp: MPEGClock.time(pts),
                                        decodeTimeStamp: dts.map { MPEGClock.time($0) } ?? .invalid)
        var size = length
        var sample: CMSampleBuffer?
        CMSampleBufferCreateReady(allocator: nil, dataBuffer: block, formatDescription: format,
                                  sampleCount: 1, sampleTimingEntryCount: 1, sampleTimingArray: &timing,
                                  sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sample)
        return sample
    }

    /// 非同期で復号を頼む。番号は `frameRefcon` で渡し、コールバックで `PendingFrameTable.take` に使う
    static func decode(_ sample: CMSampleBuffer, session: VTDecompressionSession, token: Int) -> OSStatus {
        VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample,
                                          flags: [._EnableAsynchronousDecompression],
                                          frameRefcon: UnsafeMutableRawPointer(bitPattern: token),
                                          infoFlagsOut: nil)
    }
}
