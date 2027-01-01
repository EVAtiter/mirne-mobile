import CoreVideo
import Foundation
import Synchronization
import Testing

// iOS / iPadOS 版の MPEG-2 の復号（FFmpeg）。iOS の試験のターゲットだけで流す。素材は `MPEG2Fixture`
@Suite("MPEG-2 の復号（FFmpeg）")
struct FFmpegMPEG2VideoTests {
    @Test("全部のフレームを NV12 で出し、終わりに遅れているフレームも出しきる")
    func decodesAllFrames() throws {
        let frames = Mutex<[DecodedFrame]>([])
        let decoder = FFmpegMPEG2VideoDecoder { frame in frames.withLock { $0.append(frame) } }
        let units = MPEG2Fixture.pictures()
        #expect(units.count == MPEG2Fixture.frameCount)
        for (number, unit) in units.enumerated() {
            decoder.decode(unit, pts: Int64(number) * MPEG2Fixture.frameDuration90k, dts: nil, damaged: false)
        }
        decoder.flush()
        let decoded = frames.withLock { $0 }
        #expect(decoded.count == MPEG2Fixture.frameCount)
        #expect(decoder.decodeErrors == 0)
        #expect(decoder.skippedBeforeIntra == 0)
        let first = try #require(decoded.first)
        #expect(CVPixelBufferGetPixelFormatType(first.pixelBuffer) == VideoToolboxSample.pixelFormat)
        #expect(CVPixelBufferGetWidth(first.pixelBuffer) == 320)
        #expect(CVPixelBufferGetHeight(first.pixelBuffer) == 240)
        #expect(first.sequence.width == 320)
        #expect(!first.picture.progressiveFrame)
        // 出てきたフレームの PTS は、渡した PTS の組と同じ（表示の順に並べ替えても欠けも重なりも無い）
        let expected = Set((0..<MPEG2Fixture.frameCount).map { Int64($0) * MPEG2Fixture.frameDuration90k })
        #expect(Set(decoded.map(\.pts)) == expected)
    }

    @Test("始め直すと、次の I まで捨てる")
    func resetWaitsForIntra() throws {
        let count = Mutex(0)
        let decoder = FFmpegMPEG2VideoDecoder { _ in count.withLock { $0 += 1 } }
        let units = MPEG2Fixture.pictures()
        decoder.decode(units[0], pts: 0, dts: nil, damaged: false)
        decoder.reset()
        // 2 枚目からは I が来るまで捨てる（GOP 6 なので、次の I は 6 枚目のあたり）
        for (number, unit) in units.enumerated().dropFirst() {
            decoder.decode(unit, pts: Int64(number) * MPEG2Fixture.frameDuration90k, dts: nil, damaged: false)
        }
        decoder.flush()
        let decodedCount = count.withLock { $0 }
        #expect(decoder.skippedBeforeIntra > 0)
        #expect(decodedCount > 0)
        #expect(decoder.decodeErrors == 0)
    }
}
