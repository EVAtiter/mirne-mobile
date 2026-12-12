import CoreMedia
import CoreVideo
import Foundation
import os
import VideoToolbox

/// MPEG-2 Video のスタートコード。
enum MPEG2StartCode {
    static let picture: UInt8 = 0x00
    static let sequenceHeader: UInt8 = 0xB3
    static let `extension`: UInt8 = 0xB5
    static let sequenceEnd: UInt8 = 0xB7
    static let groupOfPictures: UInt8 = 0xB8

    /// extension_start_code_identifier
    static let sequenceExtension: UInt8 = 1
    static let pictureCodingExtension: UInt8 = 8
}

/// picture_structure の値（ISO/IEC 13818-2）
enum MPEG2PictureStructure {
    static let topField: UInt8 = 1
    static let bottomField: UInt8 = 2
    static let frame: UInt8 = 3
}

/// シーケンスヘッダ（＋シーケンス拡張）から読んだもの。変わったら復号器を作り直す。
public struct MPEG2Sequence: Sendable, Equatable {
    public var width: Int
    public var height: Int
    /// aspect_ratio_information（2 = 4:3、3 = 16:9）
    public var aspectRatioCode: UInt8
    public var frameRateCode: UInt8
    public var progressiveSequence: Bool

    /// 表示のアスペクト比（幅 ÷ 高さ）。1440×1080 も 16:9 で表示する
    public var displayAspectRatio: Double {
        switch aspectRatioCode {
        case MPEG2AspectRatio.fourByThree: 4.0 / 3.0
        case MPEG2AspectRatio.sixteenByNine: 16.0 / 9.0
        case MPEG2AspectRatio.wide221: 2.21
        default: Double(width) / Double(height)
        }
    }
}

/// MPEG-2 の aspect_ratio_information の符号（MPEG-2 のシーケンスヘッダと、H.264 の SPS を写すときで共通）
enum MPEG2AspectRatio {
    /// 画素が正方形（表示の比は幅 ÷ 高さ）
    static let square: UInt8 = 1
    static let fourByThree: UInt8 = 2
    static let sixteenByNine: UInt8 = 3
    /// 2.21:1
    static let wide221: UInt8 = 4
}

/// ピクチャヘッダ（＋ピクチャ符号化拡張）から読んだもの。
public struct MPEG2PictureInfo: Sendable, Equatable {
    public enum CodingType: UInt8, Sendable { case intra = 1, predicted = 2, bidirectional = 3 }

    public var codingType: CodingType
    public var temporalReference: Int
    /// 3 = フレーム構造。1・2 はフィールド構造（地上波ではまず無い。BS の DR では動きの大きい場面で使われる）
    public var pictureStructure: UInt8 = MPEG2PictureStructure.frame
    /// 上のフィールドを先に出すか。フィールド構造のピクチャでは、最初のピクチャが上のフィールドかどうか
    public var topFieldFirst = true
    public var repeatFirstField = false
    public var progressiveFrame = false
}

/// 映像の PES とピクチャの形の数（診断用。再生ごとに数え、止めたときに 1 行で出す）。
///
/// BS の DR で動きの大きい場面が滑らかでないと報告があり（2026-12-01・Mac）、地上波には無い形
/// （フィールド構造のピクチャ・1 つの PES に 2 ピクチャ）が BS にあるかを確かめるために数える。
/// 数えるのは各 PES の最初のピクチャの見出しだけ（`MPEG2Parser.scan` が読むもの）
struct MPEG2PictureCensus: Sendable {
    private var pes = 0
    private var multiPicturePES = 0
    private var topFieldPictures = 0
    private var bottomFieldPictures = 0
    private var framePictures = 0
    private var topFieldFirst = 0
    private var progressiveFrames = 0
    private var repeatFirstField = 0

    mutating func count(_ picture: MPEG2PictureInfo, pictureCount: Int) {
        pes += 1
        if pictureCount > 1 { multiPicturePES += 1 }
        switch picture.pictureStructure {
        case MPEG2PictureStructure.topField: topFieldPictures += 1
        case MPEG2PictureStructure.bottomField: bottomFieldPictures += 1
        default:
            framePictures += 1
            if picture.topFieldFirst { topFieldFirst += 1 }
        }
        if picture.progressiveFrame { progressiveFrames += 1 }
        if picture.repeatFirstField { repeatFirstField += 1 }
    }

    /// 1 つも数えていなければ nil
    func summary(decodeErrors: Int) -> String? {
        guard pes > 0 else { return nil }
        return "PES \(pes)（2 ピクチャ以上 \(multiPicturePES)）・フィールド構造 上 \(topFieldPictures)・下 \(bottomFieldPictures)・"
            + "フレーム構造 \(framePictures)（上が先 \(topFieldFirst)）・プログレッシブ \(progressiveFrames)・RFF \(repeatFirstField)・"
            + "復号の失敗 \(decodeErrors)"
    }
}

/// PES の中身を走査して、シーケンスとピクチャの情報を拾う。
///
/// 地上デジタル放送の映像の PES は 1 ピクチャずつ（ARIB の運用）なので、最初のピクチャだけを見る。
enum MPEG2Parser {
    /// 読んだもの（シーケンスヘッダ・最初のピクチャ・ピクチャの数）
    typealias Scanned = (sequence: MPEG2Sequence?, picture: MPEG2PictureInfo?, pictureCount: Int)

    static func scan(_ data: Data) -> Scanned {
        var sequence: MPEG2Sequence?
        var picture: MPEG2PictureInfo?
        var pictures = 0
        data.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            let count = bytes.count
            var index = 0
            while index + 4 <= count {
                guard bytes[index] == 0, bytes[index + 1] == 0, bytes[index + 2] == 1 else {
                    index += 1
                    continue
                }
                let code = bytes[index + 3]
                let body = index + 4
                func byte(_ offset: Int) -> UInt8 { body + offset < count ? bytes[body + offset] : 0 }
                switch code {
                case MPEG2StartCode.sequenceHeader:
                    sequence = MPEG2Sequence(
                        width: Int(byte(0)) << 4 | Int(byte(1)) >> 4,
                        height: Int(byte(1) & 0x0F) << 8 | Int(byte(2)),
                        aspectRatioCode: byte(3) >> 4,
                        frameRateCode: byte(3) & 0x0F,
                        progressiveSequence: false)
                case MPEG2StartCode.extension:
                    let identifier = byte(0) >> 4
                    if identifier == MPEG2StartCode.sequenceExtension, sequence != nil {
                        sequence!.progressiveSequence = (byte(1) >> 3) & 1 == 1
                        sequence!.width |= (Int(byte(1) & 1) << 1 | Int(byte(2) >> 7)) << 12
                        sequence!.height |= Int((byte(2) >> 5) & 3) << 12
                    } else if identifier == MPEG2StartCode.pictureCodingExtension, picture != nil, pictures == 1 {
                        let structure = byte(2) & 3
                        picture!.pictureStructure = structure
                        // フィールド構造のピクチャでは top_field_first は 0 と決まっていて（ISO/IEC 13818-2）、先に出すのは
                        // 先に符号化したほうのフィールド（PES の最初のピクチャ）。値をそのまま読むと「下が先」になり、
                        // 上が先の BS の映像で 2 つのフィールドを逆の順に描いて、動く物に残像が出た（2026-12-01。
                        // BS の DR では動きの大きい場面がフィールド構造で、地上波には無い）
                        picture!.topFieldFirst = structure == MPEG2PictureStructure.frame
                            ? byte(3) >> 7 == 1
                            : structure == MPEG2PictureStructure.topField
                        picture!.repeatFirstField = (byte(3) >> 1) & 1 == 1
                        picture!.progressiveFrame = byte(4) >> 7 == 1
                    }
                case MPEG2StartCode.picture:
                    pictures += 1
                    if pictures == 1, let type = MPEG2PictureInfo.CodingType(rawValue: (byte(1) >> 3) & 7) {
                        picture = MPEG2PictureInfo(codingType: type, temporalReference: Int(byte(0)) << 2 | Int(byte(1)) >> 6)
                    }
                default:
                    break
                }
                index = body
            }
        }
        return (sequence, picture, pictures)
    }

    /// ここから復号を始められるか（シーケンスヘッダがあり、最初のピクチャが I）。`scan` で判定するのと同じ結果になる。
    ///
    /// 圧縮のまま溜める映像の PES ごとに呼ぶ（`PlayerEngine`）。`scan` は PES の全部を見るが、答えは最初のピクチャの見出しで
    /// ほぼ決まるので、そこで読むのをやめる（最初のピクチャが I でなければ偽、I でシーケンスヘッダを見ていれば真）。
    /// I なのにシーケンスヘッダをまだ見ていないときだけ、後ろにシーケンスヘッダがあるかを最後まで探す。
    /// DR の再生でこの判定に CPU 全体の 0.3% を使っていた（2026-11-21 の実測）
    static func isRandomAccess(_ data: Data) -> Bool {
        data.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            let count = bytes.count
            var sawSequence = false
            /// 最初のピクチャが I だったか（まだ見ていなければ nil）
            var firstIsIntra: Bool?
            var index = 0
            while index + 4 <= count {
                guard bytes[index] == 0, bytes[index + 1] == 0, bytes[index + 2] == 1 else {
                    index += 1
                    continue
                }
                let code = bytes[index + 3]
                let body = index + 4
                switch code {
                case MPEG2StartCode.sequenceHeader:
                    sawSequence = true
                    if firstIsIntra == true { return true }
                case MPEG2StartCode.picture where firstIsIntra == nil:
                    let codingByte = body + 1 < count ? bytes[body + 1] : 0
                    let intra = MPEG2PictureInfo.CodingType(rawValue: (codingByte >> 3) & 7) == .intra
                    guard intra else { return false }
                    if sawSequence { return true }
                    firstIsIntra = true
                default:
                    break
                }
                index = body
            }
            return false
        }
    }
}

/// 復号した 1 フレーム。
public struct DecodedFrame: @unchecked Sendable {
    public let pixelBuffer: CVPixelBuffer
    /// 90 kHz・巻き戻りを解いた値
    public let pts: Int64
    public let sequence: MPEG2Sequence
    public let picture: MPEG2PictureInfo
}

/// MPEG-2 Video を VideoToolbox で復号する（macOS。iOS の VideoToolbox には MPEG-2 の復号器が無いので、iOS は FFmpeg 版）。
///
/// - どのピクチャを復号に回すか（最初の I まで捨てる・先頭の B を捨てる・欠けた PES も回す）は `MPEG2PictureGate`
/// - シーケンス（大きさ・アスペクト比）が変わったら、セッションを作り直す
public final class MPEG2VideoDecoder: @unchecked Sendable {
    public typealias FrameHandler = @Sendable (DecodedFrame) -> Void

    private let onFrame: FrameHandler
    private var session: VTDecompressionSession?
    private var formatDescription: CMVideoFormatDescription?
    /// 回すピクチャを決めるまでの前半（FFmpeg 版と共通）
    private var intake = MPEG2PictureIntake()
    private let logger = Logger(subsystem: AppLog.subsystem, category: "video")

    /// 復号に出したフレームのメタデータ（`PendingFrameTable`）
    private let pending = PendingFrameTable()
    private let errors = DecodeErrorCounter()

    /// 捨てたピクチャの数（理由ごと）
    public var skippedBeforeIntra: Int { intake.gate.skippedBeforeIntra }
    public var skippedLeadingB: Int { intake.gate.skippedLeadingB }
    /// 欠けたまま復号に回したピクチャ
    public var damagedPictures: Int { intake.gate.damagedPictures }
    /// 復号の失敗の数（コールバックのスレッドからも数えるので鍵の下で。2026-12-12 に直した）
    public var decodeErrors: Int { errors.value }

    public init(onFrame: @escaping FrameHandler) {
        self.onFrame = onFrame
    }

    deinit {
        if let session {
            VTDecompressionSessionWaitForAsynchronousFrames(session)
            VTDecompressionSessionInvalidate(session)
        }
    }

    /// 1 つの PES（1 ピクチャ）を渡す。`pts` は巻き戻りを解いた値
    public func decode(_ payload: Data, pts: Int64, dts: Int64?, damaged: Bool) {
        let scanned = MPEG2Parser.scan(payload)
        if scanned.pictureCount > 1 {
            logger.debug("1 つの PES に \(scanned.pictureCount, privacy: .public) ピクチャ")
        }
        if let newSequence = intake.changedSequence(in: scanned) {
            logger.info("シーケンスが変わった: \(newSequence.width, privacy: .public)×\(newSequence.height, privacy: .public)")
            rebuildSession(for: newSequence)
        }
        guard let (picture, sequence) = intake.admit(scanned, damaged: damaged) else { return }
        submit(payload, pts: pts, dts: dts, sequence: sequence, picture: picture)
    }

    /// これまでに数えたピクチャの形を 1 行にして、数え直す（何も数えていなければ nil）
    public func takePictureSummary() -> String? {
        intake.takeSummary(decodeErrors: decodeErrors)
    }

    /// 選局し直したときなど、復号途中のものを捨てて最初の I から始め直す
    public func reset() {
        if let session {
            VTDecompressionSessionWaitForAsynchronousFrames(session)
        }
        intake.restart()
    }

    /// 送ったものの復号が終わるまで待つ
    public func flush() {
        if let session { VTDecompressionSessionWaitForAsynchronousFrames(session) }
    }

    // MARK: - VideoToolbox

    private func rebuildSession(for newSequence: MPEG2Sequence) {
        if let session {
            VTDecompressionSessionWaitForAsynchronousFrames(session)
            VTDecompressionSessionInvalidate(session)
        }
        session = nil
        intake.begin(newSequence)

        var description: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreate(allocator: nil, codecType: kCMVideoCodecType_MPEG2Video,
                                       width: Int32(newSequence.width), height: Int32(newSequence.height),
                                       extensions: nil, formatDescriptionOut: &description)
        guard let description else { return }
        formatDescription = description

        var callback = VTDecompressionOutputCallbackRecord(
            decompressionOutputCallback: { decoderReference, frameReference, status, _, imageBuffer, _, _ in
                guard let decoderReference else { return }
                let decoder = Unmanaged<MPEG2VideoDecoder>.fromOpaque(decoderReference).takeUnretainedValue()
                guard let pending = decoder.pending.take(Int(bitPattern: frameReference)) else { return }
                guard status == noErr, let imageBuffer else {
                    decoder.recordError(status)
                    return
                }
                decoder.deliver(DecodedFrame(pixelBuffer: imageBuffer, pts: pending.pts,
                                             sequence: pending.sequence, picture: pending.picture))
            },
            // セッションは deinit で無効にするので、自分を強く参照しなくてよい
            decompressionOutputRefCon: Unmanaged.passUnretained(self).toOpaque())
        var created: VTDecompressionSession?
        let status = VTDecompressionSessionCreate(allocator: nil, formatDescription: description,
                                                  decoderSpecification: nil,
                                                  imageBufferAttributes: VideoToolboxSample.imageBufferAttributes,
                                                  outputCallback: &callback, decompressionSessionOut: &created)
        if status != noErr {
            logger.error("VTDecompressionSessionCreate が失敗した: \(status, privacy: .public)")
        }
        session = created
    }

    private func submit(_ payload: Data, pts: Int64, dts: Int64?, sequence: MPEG2Sequence, picture: MPEG2PictureInfo) {
        guard let session, let formatDescription,
              let sample = VideoToolboxSample.make(payload, pts: pts, dts: dts, format: formatDescription) else { return }
        let token = pending.register(PendingFrame(pts: pts, sequence: sequence, picture: picture))
        let status = VideoToolboxSample.decode(sample, session: session, token: token)
        if status != noErr, pending.take(token) != nil {
            recordError(status)
        }
    }

    fileprivate func deliver(_ frame: DecodedFrame) {
        onFrame(frame)
    }

    fileprivate func recordError(_ status: OSStatus) {
        errors.increment()
        logger.debug("復号に失敗した: \(status, privacy: .public)")
    }
}

/// 33 ビットの PTS・PCR の巻き戻り（約 26.5 時間ごと）を解いて、単調な値にする。
public struct TimestampUnwrapper: Sendable {
    static let period: Int64 = 1 << 33
    private var last: Int64?
    private var offset: Int64 = 0

    public init() {}

    public mutating func unwrap(_ value: Int64) -> Int64 {
        if let last {
            let candidate = value + offset
            if candidate < last - Self.period / 2 { offset += Self.period }
            if candidate > last + Self.period / 2 { offset -= Self.period }
        }
        let result = value + offset
        last = result
        return result
    }

    public mutating func reset() {
        last = nil
        offset = 0
    }
}
