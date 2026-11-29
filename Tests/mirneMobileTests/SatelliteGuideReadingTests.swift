import Foundation
import Testing

@Suite("BS の番組表の読み方（他 TS の番組表・拡張形式の番組名・版数表）")
struct SatelliteGuideReadingTests {
    private let now = SISample.date(2026, 11, 4, 21, 30)
    private let networkID = Int(SISample.originalNetworkID)
    private let transportStreamID = Int(SISample.transportStreamID)
    private let serviceID: UInt16 = 1024

    private func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("mirne-mobile-bs-\(UUID().uuidString)").appendingPathComponent("epg.sqlite")
    }

    /// 短形式イベント記述子が無く、拡張形式の「番組名」だけがある番組
    private var extendedOnly: SISample.Event {
        .init(eventID: 21, start: SISample.time(2026, 11, 4, 22, 0), hours: 1, minutes: 0, title: nil,
              extendedItems: [(SISample.extendedTitleLabel, SISample.next)])
    }

    private func section(tableID: UInt8, events: [SISample.Event], titleFromExtendedItem: Bool = false) -> EITSection {
        SITables.parseEIT(SISample.eit(tableID: tableID, serviceID: serviceID, version: 0, sectionNumber: 0, events: events),
                          titleFromExtendedItem: titleFromExtendedItem)!
    }

    private func titles(_ store: EPGStore) -> [String] {
        store.events(networkID: networkID, transportStreamID: transportStreamID, serviceID: Int(serviceID),
                     overlapping: SISample.date(2026, 11, 3, 0, 0)..<SISample.date(2026, 11, 13, 0, 0)).map(\.title)
    }

    @Test("拡張形式の「番組名」は、BS の読み方のときだけ番組名にする（地上の読み方では載せない）")
    func extendedTitleOnlyForSatellite() {
        #expect(section(tableID: 0x58, events: [extendedOnly]).events.isEmpty)
        let event = section(tableID: 0x58, events: [extendedOnly], titleFromExtendedItem: true).events.first
        #expect(event?.title == "次")
        #expect(event?.text == "")
        #expect(event?.titleFromExtendedItem == true)
    }

    @Test("記述子をまたいで分かれた「番組名」は、名前の空の続きをバイトのままつないでから文字にする（2 バイトの文字の途中で切れても化けない）")
    func extendedTitleContinuesAcrossDescriptors() {
        // 「番組次」を「番組」＋「次」の前半 1 バイトと、「次」の後半 1 バイトに分ける
        let event = SISample.Event(eventID: 22, start: SISample.time(2026, 11, 4, 22, 0), hours: 1, minutes: 0, title: nil,
                                   extendedDescriptors: [[(SISample.extendedTitleLabel, SISample.title + [SISample.next[0]])],
                                                         [([], [SISample.next[1]])]])
        #expect(section(tableID: 0x58, events: [event], titleFromExtendedItem: true).events.first?.title == "番組次")
    }

    @Test("同じ名前の項目が続けば別の項目として、それぞれを初めの状態から文字にしてつなぐ")
    func repeatedLabelIsSeparateItem() {
        // 1 つ目は英数の集合へ切り替えたまま終わる（LS1 で G1 を呼ぶと、初めの状態では G1 は英数）。2 つ目は漢字から読む
        let event = SISample.Event(eventID: 23, start: SISample.time(2026, 11, 4, 22, 0), hours: 1, minutes: 0, title: nil,
                                   extendedItems: [(SISample.extendedTitleLabel, SISample.title + [0x0E, 0x41]),
                                                   (SISample.extendedTitleLabel, SISample.next)])
        #expect(section(tableID: 0x58, events: [event], titleFromExtendedItem: true).events.first?.title == "番組Ａ次")   // 英数の集合は全角で出る
    }

    @Test("短形式イベント記述子があれば、BS の読み方でもそちらの番組名を使う")
    func shortEventWins() {
        var event = extendedOnly
        event.title = SISample.title
        let parsed = section(tableID: 0x50, events: [event], titleFromExtendedItem: true).events.first
        #expect(parsed?.title == "番組")
        #expect(parsed?.titleFromExtendedItem == false)
    }

    @Test("他 TS の番組表（0x60〜0x6F）は、BS の保存のときだけ入れる")
    func otherTransportStreamsOnlyWhenAsked() throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let store = try EPGStore(fileURL: file)
        var event = extendedOnly
        event.title = SISample.title
        let other = section(tableID: 0x60, events: [event])
        store.save([other], receivedAt: now)
        store.flush()
        #expect(titles(store).isEmpty)
        store.save([other], receivedAt: now, includesOtherTransportStreams: true)
        store.flush()
        #expect(titles(store) == ["番組"])
    }

    @Test("拡張形式から番組名を取った番組は、基本情報の番組を上書きしない（どちらの順で届いても基本情報が残る）")
    func extendedTitleDoesNotOverwriteBasic() throws {
        var basic = extendedOnly
        basic.title = SISample.title
        basic.extendedItems = []
        let basicSection = section(tableID: 0x50, events: [basic], titleFromExtendedItem: true)
        let extendedSection = section(tableID: 0x58, events: [extendedOnly], titleFromExtendedItem: true)
        for order in [[basicSection, extendedSection], [extendedSection, basicSection]] {
            let file = temporaryFile()
            defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
            let store = try EPGStore(fileURL: file)
            for item in order { store.save([item], receivedAt: now, includesOtherTransportStreams: true) }
            store.flush()
            #expect(titles(store) == ["番組"])
        }
    }

    @Test("版数が全部 0xFF の版数表は、番組表が溜まっていない（衛星を受信していない）")
    func receivedVersions() {
        let records: [(nid: Int, tsid: Int, sid: Int, flags: UInt16)] = [(4, 0x4010, 101, 0xC000), (4, 0x4010, 102, 0x0000)]
        #expect(!EPGFormat.hasReceivedVersions(inVersionTable: SyntheticEPG.versionTable(records: records, version: 0xFF)))
        #expect(EPGFormat.hasReceivedVersions(inVersionTable: SyntheticEPG.versionTable(records: records, version: 3)))
        #expect(!EPGFormat.hasReceivedVersions(inVersionTable: Data()))
    }

    @Test("版数表を、残すサービスのレコードだけに絞る（同じサービスは 1 つ・件数を書き直す・長さの違うレコードもそのまま）")
    func versionTableKeeping() {
        let records: [(nid: Int, tsid: Int, sid: Int, flags: UInt16)] = [
            (4, 0x4010, 101, 0xC000), (4, 0x4010, 140, 0x8000), (4, 0x4010, 200, 0x0000),
            (4, 0x4010, 101, 0xC000), (4, 0x4011, 141, 0xC000),
        ]
        let table = SyntheticEPG.versionTable(records: records)
        let keeping: Set<EPGStore.ServiceKey> = [
            .init(networkID: 4, transportStreamID: 0x4010, serviceID: 101),
            .init(networkID: 4, transportStreamID: 0x4010, serviceID: 140),
            .init(networkID: 4, transportStreamID: 0x4010, serviceID: 200),
        ]
        let kept = EPGFormat.versionTable(table, keeping: keeping)
        let services = EPGFormat.services(inVersionTable: kept)
        #expect(services.map(\.serviceID) == [101, 140])
        #expect(services.map(\.hasExtended) == [true, false])
        #expect(EPGFormat.u16([UInt8](kept), EPGFormat.versionTableCountOffset) == 2)
        #expect(kept.count == EPGFormat.versionTableHeaderSize + 144 + 76)
    }
}
