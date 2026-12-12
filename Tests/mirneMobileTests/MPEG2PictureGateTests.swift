import Foundation
import Testing

// MPEG-2 のピクチャを復号に回すかの判断（VideoToolbox と FFmpeg で共通）
@Suite("MPEG-2 のピクチャを回すかの判断")
struct MPEG2PictureGateTests {
    private func picture(_ type: MPEG2PictureInfo.CodingType) -> MPEG2PictureInfo {
        MPEG2PictureInfo(codingType: type, temporalReference: 0)
    }

    @Test("シーケンスヘッダ付きの I まで捨てる")
    func waitsForIntraWithSequenceHeader() {
        var gate = MPEG2PictureGate()
        let admitted1 = gate.admit(picture(.predicted), hasSequenceHeader: false, damaged: false)
        #expect(!admitted1)
        let admitted2 = gate.admit(picture(.bidirectional), hasSequenceHeader: false, damaged: false)
        #expect(!admitted2)
        // シーケンスヘッダの無い I でも始めない
        let admitted3 = gate.admit(picture(.intra), hasSequenceHeader: false, damaged: false)
        #expect(!admitted3)
        let admitted4 = gate.admit(picture(.intra), hasSequenceHeader: true, damaged: false)
        #expect(admitted4)
        #expect(gate.skippedBeforeIntra == 3)
    }

    @Test("I の直後の B は、最初の P を回すまで捨てる")
    func skipsLeadingBidirectionalUntilPredicted() {
        var gate = MPEG2PictureGate()
        let admitted5 = gate.admit(picture(.intra), hasSequenceHeader: true, damaged: false)
        #expect(admitted5)
        let admitted6 = gate.admit(picture(.bidirectional), hasSequenceHeader: false, damaged: false)
        #expect(!admitted6)
        let admitted7 = gate.admit(picture(.bidirectional), hasSequenceHeader: false, damaged: false)
        #expect(!admitted7)
        let admitted8 = gate.admit(picture(.predicted), hasSequenceHeader: false, damaged: false)
        #expect(admitted8)
        let admitted9 = gate.admit(picture(.bidirectional), hasSequenceHeader: false, damaged: false)
        #expect(admitted9)
        #expect(gate.skippedLeadingB == 2)
    }

    @Test("欠けたピクチャも回し、数だけ数える")
    func admitsDamagedPictures() {
        var gate = MPEG2PictureGate()
        let admitted10 = gate.admit(picture(.intra), hasSequenceHeader: true, damaged: true)
        #expect(admitted10)
        let admitted11 = gate.admit(picture(.predicted), hasSequenceHeader: false, damaged: true)
        #expect(admitted11)
        #expect(gate.damagedPictures == 2)
    }

    @Test("捨てたピクチャは、欠けていても数えない（回したものだけ数える）")
    func countsOnlyAdmittedDamage() {
        var gate = MPEG2PictureGate()
        let skipped = gate.admit(picture(.predicted), hasSequenceHeader: false, damaged: true)
        #expect(!skipped)
        #expect(gate.damagedPictures == 0)
        #expect(gate.skippedBeforeIntra == 1)
    }

    @Test("始め直すと、また I まで捨てる")
    func restartWaitsForIntraAgain() {
        var gate = MPEG2PictureGate()
        let admitted12 = gate.admit(picture(.intra), hasSequenceHeader: true, damaged: false)
        #expect(admitted12)
        let admitted13 = gate.admit(picture(.predicted), hasSequenceHeader: false, damaged: false)
        #expect(admitted13)
        gate.restart()
        let admitted14 = gate.admit(picture(.predicted), hasSequenceHeader: false, damaged: false)
        #expect(!admitted14)
        let admitted15 = gate.admit(picture(.intra), hasSequenceHeader: true, damaged: false)
        #expect(admitted15)
        let admitted16 = gate.admit(picture(.bidirectional), hasSequenceHeader: false, damaged: false)
        #expect(!admitted16)
    }
}

@Suite("MPEG-2 のピクチャの形の数（診断用）")
struct MPEG2PictureCensusTests {
    @Test("フィールド構造・フレーム構造・2 ピクチャの PES を数え、何も数えていなければ出さない")
    func countsStructures() {
        var census = MPEG2PictureCensus()
        #expect(census.summary(decodeErrors: 0) == nil)
        var top = MPEG2PictureInfo(codingType: .intra, temporalReference: 0)
        top.pictureStructure = 1
        top.topFieldFirst = false   // フィールド構造では top_field_first は 0
        census.count(top, pictureCount: 2)
        var frame = MPEG2PictureInfo(codingType: .predicted, temporalReference: 1)
        frame.progressiveFrame = true
        frame.repeatFirstField = true
        census.count(frame, pictureCount: 1)
        #expect(census.summary(decodeErrors: 3)
            == "PES 2（2 ピクチャ以上 1）・フィールド構造 上 1・下 0・フレーム構造 1（上が先 1）・プログレッシブ 1・RFF 1・復号の失敗 3")
    }
}

@Suite("MPEG-2 のピクチャの見出しの読み方")
struct MPEG2ParserFieldOrderTests {
    /// ピクチャヘッダ（I）とピクチャ符号化拡張だけの PES。`structure` は picture_structure、`topFieldFirst` は top_field_first の値
    private func pes(structure: UInt8, topFieldFirst: Bool) -> Data {
        let pictureHeader: [UInt8] = [0, 0, 1, MPEG2StartCode.picture, 0x00, 0x08, 0xFF, 0xF8]
        let codingExtension: [UInt8] = [0, 0, 1, MPEG2StartCode.extension, 0x8F, 0xFF, 0xF0 | structure,
                                        topFieldFirst ? 0x80 : 0x00, 0x00]
        return Data(pictureHeader + codingExtension)
    }

    @Test("フレーム構造は top_field_first のまま。フィールド構造は、最初のピクチャが上のフィールドなら上が先")
    func fieldOrder() {
        #expect(MPEG2Parser.scan(pes(structure: 3, topFieldFirst: true)).picture?.topFieldFirst == true)
        #expect(MPEG2Parser.scan(pes(structure: 3, topFieldFirst: false)).picture?.topFieldFirst == false)
        // フィールド構造では top_field_first は 0（決まり）。BS の DR の上のフィールドから始まる形
        let top = MPEG2Parser.scan(pes(structure: 1, topFieldFirst: false)).picture
        #expect(top?.pictureStructure == 1)
        #expect(top?.topFieldFirst == true)
        #expect(MPEG2Parser.scan(pes(structure: 2, topFieldFirst: false)).picture?.topFieldFirst == false)
    }
}

