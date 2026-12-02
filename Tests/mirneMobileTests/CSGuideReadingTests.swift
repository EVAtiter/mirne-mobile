import Foundation
import Testing

@Suite("CS の番組表の読み方（版数表の CS の形・頼むサービス）")
struct CSGuideReadingTests {
    /// CS の形のレコード（flags 0xA000）だけの版数表
    private let records: [(nid: Int, tsid: Int, sid: Int, flags: UInt16)] = [
        (6, 0x6020, 55, 0xA000), (7, 0x7040, 296, 0xA000), (7, 0x7040, 800, 0xA000),
    ]

    private func channel(_ serviceType: Int, broadcastingType: Int = BroadcastingType.cs) -> Channel {
        Channel(broadcastingType: broadcastingType, networkID: 7, transportStreamID: 0x7040, serviceID: 296, serviceType: serviceType,
                channelNumber: 296, serviceName: "テスト局1")
    }

    @Test("CS の形のレコードは 80 バイトで歩き、版数のブロックが 1 つでも基本と拡張の両方を頼む")
    func csFormRecords() {
        let table = SyntheticEPG.versionTable(records: records)
        #expect(table.count == EPGFormat.versionTableHeaderSize + 80 * records.count)
        let services = EPGFormat.services(inVersionTable: table)
        #expect(services.map(\.serviceID) == [55, 296, 800])
        #expect(services.allSatisfy { $0.hasBasic && $0.hasExtended })

        let body = [UInt8](EPGFormat.requestBody(services: services))
        for index in 0..<services.count {
            let record = EPGFormat.requestHeaderSize + EPGFormat.requestRecordSize * index
            let basic = body[(record + EPGFormat.requestBasicBitmapOffset)..<(record + EPGFormat.requestBasicBitmapOffset + EPGFormat.requestBitmapSize)]
            let extended = body[(record + EPGFormat.requestExtendedBitmapOffset)..<(record + EPGFormat.requestExtendedBitmapOffset + EPGFormat.requestBitmapSize)]
            #expect(basic.allSatisfy { $0 == 0xFF })
            #expect(extended.allSatisfy { $0 == 0xFF })
        }
    }

    @Test("CS の形の後ろに知らない flags があれば、そこで止まる")
    func stopsAtUnknownFlags() {
        let table = SyntheticEPG.versionTable(records: [records[0], (7, 0x7040, 296, 0x1000), records[2]])
        #expect(EPGFormat.services(inVersionTable: table).map(\.serviceID) == [55])
    }

    @Test("CS の版数表も、版数が全部 0xFF なら番組表が溜まっていない（受信していない）")
    func receivedVersions() {
        #expect(!EPGFormat.hasReceivedVersions(inVersionTable: SyntheticEPG.versionTable(records: records, version: 0xFF)))
        #expect(EPGFormat.hasReceivedVersions(inVersionTable: SyntheticEPG.versionTable(records: records, version: 3)))
    }

    @Test("CS の版数表を絞っても、80 バイトのレコードはそのまま残る")
    func keepingCSRecords() {
        let keeping: Set<EPGStore.ServiceKey> = [.init(networkID: 6, transportStreamID: 0x6020, serviceID: 55),
                                                 .init(networkID: 7, transportStreamID: 0x7040, serviceID: 800)]
        let kept = EPGFormat.versionTable(SyntheticEPG.versionTable(records: records), keeping: keeping)
        #expect(kept.count == EPGFormat.versionTableHeaderSize + 80 * 2)
        #expect(EPGFormat.services(inVersionTable: kept).map(\.serviceID) == [55, 800])
    }

    @Test("頼むサービス：CS はデータのサービスのほか全部（宣伝のサービスも）、BS はテレビのサービスだけ")
    func requestedServices() {
        #expect(channel(Channel.televisionServiceType).requestsSatelliteProgramGuide)
        #expect(channel(165).requestsSatelliteProgramGuide)
        #expect(!channel(Channel.dataServiceType).requestsSatelliteProgramGuide)
        #expect(channel(Channel.televisionServiceType, broadcastingType: BroadcastingType.bs).requestsSatelliteProgramGuide)
        #expect(!channel(161, broadcastingType: BroadcastingType.bs).requestsSatelliteProgramGuide)
        #expect(!channel(Channel.dataServiceType, broadcastingType: BroadcastingType.bs).requestsSatelliteProgramGuide)
    }

    @Test("衛星は BS と CS（拡張形式の番組名・他 TS の番組表を使う）")
    func satelliteBands() {
        #expect(BroadcastingType.isSatellite(BroadcastingType.bs))
        #expect(BroadcastingType.isSatellite(BroadcastingType.cs))
        #expect(!BroadcastingType.isSatellite(BroadcastingType.terrestrial))
    }
}
