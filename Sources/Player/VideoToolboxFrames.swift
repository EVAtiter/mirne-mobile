import CoreMedia
import CoreVideo
import Foundation
import os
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

/// VideoToolbox の復号のセッション（MPEG-2・H.264 で共通）。作る・頼む・結果を受ける・失敗を数える・捨てるを受け持つ。
/// どのフレームを復号に回すかと、いつ作り直すかは、それぞれの復号器が決める
/// （前は 2 つの復号器に同じ作りの写しがあり、使えなくなったセッションを作り直すのは H.264 だけだった）。
///
/// `rebuild`・`submit`・`discardIfInvalidated` は 1 つのスレッドから順に呼ぶ。結果のコールバックは VideoToolbox のスレッドから来る
final class VideoToolboxSession: @unchecked Sendable {
    private let onFrame: @Sendable (DecodedFrame) -> Void
    /// ログに出す名前（「MPEG-2」「H.264」）
    private let name: String
    private let logger = Logger(subsystem: AppLog.subsystem, category: "video")
    private var session: VTDecompressionSession?
    private var format: CMVideoFormatDescription?
    /// 復号に出したフレームのメタデータ
    private let pending = PendingFrameTable()
    /// コールバックのスレッドからも変わるもの
    private let lock = NSLock()
    private var errors = 0
    private var invalidated = false

    init(name: String, onFrame: @escaping @Sendable (DecodedFrame) -> Void) {
        self.name = name
        self.onFrame = onFrame
    }

    deinit { discard() }

    /// 復号を頼めるか
    var isReady: Bool { session != nil }
    /// 復号の失敗の数
    var decodeErrors: Int { lock.withLock { errors } }

    /// 今のセッションを捨てて、この書式で作る（作れなければ `isReady` は偽のまま）
    func rebuild(format: CMVideoFormatDescription) {
        discard()
        self.format = format
        var callback = VTDecompressionOutputCallbackRecord(
            decompressionOutputCallback: { reference, frameReference, status, _, imageBuffer, _, _ in
                guard let reference else { return }
                Unmanaged<VideoToolboxSession>.fromOpaque(reference).takeUnretainedValue()
                    .finish(token: Int(bitPattern: frameReference), status: status, imageBuffer: imageBuffer)
            },
            // セッションは deinit で無効にするので、自分を強く参照しなくてよい
            decompressionOutputRefCon: Unmanaged.passUnretained(self).toOpaque())
        let status = VTDecompressionSessionCreate(allocator: nil, formatDescription: format, decoderSpecification: nil,
                                                  imageBufferAttributes: VideoToolboxSample.imageBufferAttributes,
                                                  outputCallback: &callback, decompressionSessionOut: &session)
        if status != noErr {
            logger.error("\(self.name, privacy: .public) の VTDecompressionSessionCreate が失敗した: \(status, privacy: .public)")
        }
    }

    /// 送ったものの復号が終わるまで待って、セッションを捨てる
    func discard() {
        if let session {
            VTDecompressionSessionWaitForAsynchronousFrames(session)
            VTDecompressionSessionInvalidate(session)
        }
        session = nil
        lock.withLock { invalidated = false }
    }

    /// セッションが使えなくなっていたら（`kVTInvalidSessionErr`）捨てて true を返す。復号器は、次のフレームを頼む前に呼んで作り直す。
    /// iOS はアプリが裏へ回るとハードウェアの復号のセッションを無効にするので、戻ってから同じ録画を張り直すと、
    /// 書式が同じでセッションが作り直されず、復号が全部失敗して絵が出なくなる（2026-11-21・iPadOS 27.2.1 の H.264 で実測）
    func discardIfInvalidated() -> Bool {
        guard lock.withLock({ invalidated }) else { return false }
        logger.info("\(self.name, privacy: .public) の復号のセッションが使えなくなったので作り直す")
        discard()
        return true
    }

    /// 1 フレームの復号を頼む（結果は `onFrame`。セッションが無ければ何もしない）
    func submit(_ data: Data, pts: Int64, dts: Int64?, sequence: MPEG2Sequence, picture: MPEG2PictureInfo) {
        guard let session, let format,
              let sample = VideoToolboxSample.make(data, pts: pts, dts: dts, format: format) else { return }
        let token = pending.register(PendingFrame(pts: pts, sequence: sequence, picture: picture))
        let status = VideoToolboxSample.decode(sample, session: session, token: token)
        if status != noErr { finish(token: token, status: status, imageBuffer: nil) }
    }

    /// 送ったものの復号が終わるまで待つ
    func flush() {
        if let session { VTDecompressionSessionWaitForAsynchronousFrames(session) }
    }

    /// 1 フレームの結果。同じ番号で 2 度呼ばれても（頼んだときの失敗とコールバック）1 度だけ扱う
    func finish(token: Int, status: OSStatus, imageBuffer: CVImageBuffer?) {
        guard let frame = pending.take(token) else { return }
        guard status == noErr, let imageBuffer else {
            recordFailure(status)
            return
        }
        onFrame(DecodedFrame(pixelBuffer: imageBuffer, pts: frame.pts, sequence: frame.sequence, picture: frame.picture))
    }

    /// 失敗を数え、セッションが使えなくなった誤りなら覚えておく
    func recordFailure(_ status: OSStatus) {
        lock.withLock {
            errors += 1
            if status == kVTInvalidSessionErr { invalidated = true }
        }
        logger.debug("\(self.name, privacy: .public) の復号に失敗した: \(status, privacy: .public)")
    }
}
