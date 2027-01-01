import CoreVideo
import Foundation
import Testing
import VideoToolbox

/// MPEG-2 の復号の試験の素材（macOS の VideoToolbox と iOS の FFmpeg で共通）。
/// ffmpeg の testsrc2 を mpeg2video で符号化したもの（放送の中身は含まない）：
/// 320×240・上のフィールドが先のインターレース・GOP 6・B 2 枚・12 フレーム
enum MPEG2Fixture {
    /// 素材のフレーム数
    static let frameCount = 12
    /// 29.97 fps の 1 フレーム（90 kHz）
    static let frameDuration90k: Int64 = 3003

    /// ES をピクチャごとに切る。シーケンスヘッダ・GOP ヘッダは続くピクチャの側に付ける（PES 1 つ = ピクチャ 1 つの形）
    static func pictures() -> [Data] {
        let data = NasneFixture.data("video/synthetic_320x240i.m2v")
        let bytes = [UInt8](data)
        var starts: [Int] = []
        var hasPicture = false
        var unitStart: Int?
        var index = 0
        while let found = StartCode.next(in: bytes, from: index), found + StartCode.length < bytes.count {
            index = found
            let code = bytes[index + StartCode.length]
            if code == MPEG2StartCode.sequenceHeader || code == MPEG2StartCode.groupOfPictures || code == MPEG2StartCode.picture {
                if unitStart != nil, hasPicture {
                    starts.append(index)
                    unitStart = index
                    hasPicture = false
                } else if unitStart == nil {
                    unitStart = index
                    starts.append(index)
                }
                if code == MPEG2StartCode.picture { hasPicture = true }
            }
            index += StartCode.length + 1
        }
        let bounds = starts + [bytes.count]
        return zip(bounds, bounds.dropFirst()).map { data.subdata(in: $0..<$1) }
    }
}

#if os(macOS)
@Suite("MPEG-2 の復号（VideoToolbox）")
struct MPEG2DecoderTests {
    private func decode(_ units: some Sequence<Data>, with decoder: MPEG2VideoDecoder) {
        for (number, unit) in units.enumerated() {
            decoder.decode(unit, pts: Int64(number) * MPEG2Fixture.frameDuration90k, dts: nil, damaged: false)
        }
        decoder.flush()
    }

    @Test("全部のフレームを復号し、大きさとインターレースを渡す")
    func decodesAllFrames() throws {
        let collector = FrameCollector()
        let decoder = MPEG2VideoDecoder { collector.add($0) }
        decode(MPEG2Fixture.pictures(), with: decoder)
        #expect(collector.all.count == MPEG2Fixture.frameCount)
        #expect(decoder.decodeErrors == 0)
        let first = try #require(collector.all.first)
        #expect(first.sequence.width == 320 && first.sequence.height == 240)
        #expect(!first.picture.progressiveFrame)
    }

    @Test("セッションが使えなくなったら、シーケンスが同じでも次のシーケンスヘッダ付きの I で作り直して続ける")
    func rebuildsInvalidatedSession() {
        let units = MPEG2Fixture.pictures()
        let collector = FrameCollector()
        let decoder = MPEG2VideoDecoder { collector.add($0) }
        decode(units, with: decoder)
        decoder.session.recordFailure(kVTInvalidSessionErr)
        // GOP の途中からは、次の I まで回さない
        decoder.decode(units[1], pts: 0, dts: nil, damaged: false)
        decoder.flush()
        #expect(!decoder.session.isReady)
        #expect(collector.all.count == MPEG2Fixture.frameCount)
        decode(units, with: decoder)
        #expect(decoder.session.isReady)
        #expect(collector.all.count == MPEG2Fixture.frameCount * 2)
        // 数えるのは、使えなくなったときの 1 回だけ
        #expect(decoder.decodeErrors == 1)
    }

    @Test("使えなくなった以外の失敗では、セッションを捨てない")
    func keepsSessionAfterOtherFailure() {
        let collector = FrameCollector()
        let decoder = MPEG2VideoDecoder { collector.add($0) }
        decode(MPEG2Fixture.pictures().prefix(1), with: decoder)
        decoder.session.recordFailure(kVTVideoDecoderBadDataErr)
        #expect(!decoder.session.discardIfInvalidated())
        #expect(decoder.session.isReady)
    }
}
#endif
