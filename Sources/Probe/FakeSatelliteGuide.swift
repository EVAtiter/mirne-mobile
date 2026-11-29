import Foundation

// 偽の nasne の BS（衛星を受信していない nasne でも、BS の番組表・予約の局・ライブの局のメニューを画面で確かめるため）。
//
// 架空の BS の局（局名は「テスト局BS…」）の局の一覧・版数表・番組表（EPGGet の応答）・ライブの局（Browse）を作って返す。
// 番組は、起動した日の朝 4 時から 2 日分を 1 時間ずつ並べる（番組名は「BSテスト番組…」）。
// ライブの局の配信の在りかは偽の nasne を指すが、配信は返さないので映らない（メニューの節を見るためだけ）。
// 局の ID は BS のネットワーク（4）と、補助のサービスの見分けを確かめる serviceID（102 は補助・191〜192 は同じ TS の独立の局）。

enum FakeSatelliteGuide {
    struct Station {
        var transportStreamID: Int
        var serviceID: Int
        var serviceType: Int
        var name: String
    }

    /// BS のネットワーク（original_network_id）
    static let networkID = 4
    /// 局（テレビ 6・データ 1）。一覧の順はチャンネル番号の順と違えておく（並べ替えを確かめる）
    static let stations: [Station] = [
        Station(transportStreamID: 0x4031, serviceID: 191, serviceType: Channel.televisionServiceType, name: "テスト局BS191"),
        Station(transportStreamID: 0x4010, serviceID: 101, serviceType: Channel.televisionServiceType, name: "テスト局BS101"),
        Station(transportStreamID: 0x4010, serviceID: 102, serviceType: Channel.televisionServiceType, name: "テスト局BS102"),
        Station(transportStreamID: 0x4011, serviceID: 141, serviceType: Channel.televisionServiceType, name: "テスト局BS141"),
        Station(transportStreamID: 0x4031, serviceID: 192, serviceType: Channel.televisionServiceType, name: "テスト局BS192"),
        Station(transportStreamID: 0x4012, serviceID: 151, serviceType: Channel.televisionServiceType, name: "テスト局BS151"),
        Station(transportStreamID: 0x4040, serviceID: 700, serviceType: 0xC0, name: "テスト局BSデータ"),
    ]
    /// 番組を並べる日数と、1 つの番組の長さ（分）
    static let days = 2
    static let programMinutes = 60
    /// 版数のブロックに入れる版数（0xFF でなければ「受信している」）
    static let version: UInt8 = 1

    // MARK: - 局の一覧

    static func channelListJSON() -> Data {
        let items = stations.map { station -> [String: Any] in
            ["networkId": networkID, "transportStreamId": station.transportStreamID, "serviceId": station.serviceID,
             "serviceType": station.serviceType, "tmporaryServiceFlag": 0, "contract": 0, "remoteControlKeyId": 0,
             "freeCAMode": 0, "channelNumber": station.serviceID, "branchNumber": 0, "serviceProviderName": "",
             "serviceName": station.name, "freqChannelNo": "0", "remoteInhibitFlag": 0]
        }
        let object: [String: Any] = ["errorcode": 0, "number": items.count, "channel": items]
        return (try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted])) ?? Data()
    }

    // MARK: - 版数表

    /// テレビの局に基本と拡張の版数のブロック（0xC000）、データの局はブロック無し（0x0000）
    static func versionTable() -> Data {
        var bytes = [UInt8](repeating: 0, count: EPGFormat.versionTableHeaderSize)
        EPGFormat.put16(&bytes, EPGFormat.versionTableCountOffset, UInt16(stations.count))
        for station in stations {
            let television = station.serviceType == Channel.televisionServiceType
            var record = [UInt8](repeating: 0, count: EPGFormat.versionTableRecordHeaderSize)
            EPGFormat.put16(&record, 0, UInt16(networkID))
            EPGFormat.put16(&record, 2, UInt16(station.transportStreamID))
            EPGFormat.put16(&record, 4, UInt16(station.serviceID))
            EPGFormat.put16(&record, 6, television ? EPGFormat.versionTableBasicFlag | EPGFormat.versionTableExtendedFlag : 0)
            bytes += record
            guard television else { continue }
            for _ in 0..<2 {
                bytes += [UInt8(days * 4), 0, 0, 0]
                bytes += [UInt8](repeating: version, count: EPGFormat.versionTableBlockSize - EPGFormat.versionTableBlockDaysSize)
            }
        }
        return Data(bytes)
    }

    // MARK: - 番組表（EPGGet の応答）

    /// 番組表の応答（平文 = 4 バイトの接頭辞 + EIT のセクション。zlib で包み、XOR をかける）
    static func epgResponse(now: Date = Date()) -> Data {
        var plain: [UInt8] = [0, 0, 0, 0]
        let start = ProgramGuide.day(containing: now).start
        for station in stations where station.serviceType == Channel.televisionServiceType {
            let count = days * 24 * 60 / programMinutes
            // 1 つのセクションに 8 番組ずつ
            for (sectionNumber, first) in stride(from: 0, to: count, by: 8).enumerated() {
                let events = (first..<min(first + 8, count)).map { index in
                    (eventID: index + 1, start: start.addingTimeInterval(TimeInterval(index * programMinutes * 60)),
                     title: "BSテスト番組\(station.serviceID)-\(index + 1)")
                }
                plain += section(station: station, sectionNumber: sectionNumber * 8, events: events)
            }
        }
        let deflated = (try? (Data(plain) as NSData).compressed(using: .zlib) as Data) ?? Data()
        let adler = ZlibStream.adler32(plain)
        let zlib = [ZlibStream.headerFirstByte, 0x9C] + [UInt8](deflated)
            + [UInt8(adler >> 24), UInt8(adler >> 16 & 0xFF), UInt8(adler >> 8 & 0xFF), UInt8(adler & 0xFF)]
        return Data(zlib.map { $0 ^ EPGFormat.xorKey })
    }

    /// EIT[schedule actual] の基本のセクション（table_id 0x50）
    static func section(station: Station, sectionNumber: Int, events: [(eventID: Int, start: Date, title: String)]) -> [UInt8] {
        let tableID: UInt8 = 0x50
        var body: [UInt8] = [UInt8(station.serviceID >> 8), UInt8(station.serviceID & 0xFF), 0xC1 | version << 1,
                             UInt8(sectionNumber), UInt8(sectionNumber),
                             UInt8(station.transportStreamID >> 8), UInt8(station.transportStreamID & 0xFF),
                             UInt8(networkID >> 8), UInt8(networkID & 0xFF), UInt8(sectionNumber), tableID]
        for event in events {
            let title = aribText(event.title)
            let content: [UInt8] = [0x6A, 0x70, 0x6E, UInt8(title.count)] + title + [0]
            let descriptors: [UInt8] = [SITables.shortEventDescriptor, UInt8(content.count)] + content
            body += [UInt8(event.eventID >> 8), UInt8(event.eventID & 0xFF)] + time(event.start)
                + [bcd(programMinutes / 60), bcd(programMinutes % 60), 0]
                + [0x80 | UInt8(descriptors.count >> 8), UInt8(descriptors.count & 0xFF)] + descriptors
        }
        let length = body.count + 4
        var bytes = [tableID, 0xF0 | UInt8(length >> 8), UInt8(length & 0xFF)] + body
        let crc = PSI.crc32(bytes)
        bytes += [UInt8(crc >> 24), UInt8(crc >> 16 & 0xFF), UInt8(crc >> 8 & 0xFF), UInt8(crc & 0xFF)]
        return bytes
    }

    /// 日本時間の時刻を MJD ＋ BCD の 5 バイトに
    static func time(_ date: Date) -> [UInt8] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = NasneDateTime.timeZone
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let day = utc.date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day))!
        let mjd = Int(day.timeIntervalSince1970 / 86_400) + 40_587
        return [UInt8(mjd >> 8), UInt8(mjd & 0xFF), bcd(parts.hour ?? 0), bcd(parts.minute ?? 0), bcd(parts.second ?? 0)]
    }

    static func bcd(_ value: Int) -> UInt8 { UInt8((value / 10) << 4 | value % 10) }

    /// 文字を ARIB の符号に（全角にしてから JIS X 0208 の 2 バイトに。初めの状態の G0 は漢字の集合）
    static func aribText(_ text: String) -> [UInt8] {
        let wide = text.applyingTransform(.fullwidthToHalfwidth, reverse: true) ?? text
        let euc = wide.data(using: .japaneseEUC) ?? Data()
        return euc.map { $0 & 0x7F }
    }

    // MARK: - ライブの局（Browse）

    /// BS の帯域の container の DIDL（テレビの局ごとに 1 つの item・配信の在りかは DR だけ）
    static func liveDIDL(host: String, container: String) -> String {
        let port = FakeNasneCommand.profile.ports.webVideo
        let items = stations.filter { $0.serviceType == Channel.televisionServiceType }.map { station in
            let query = String(format: "nid=%x&amp;tsid=%x&amp;svid=%x", networkID, station.transportStreamID, station.serviceID)
            return """
                <item id="\(container)/ch?\(query)" parentID="\(container)" restricted="1">\
                <dc:title>BSテスト番組</dc:title><upnp:class>object.item.videoItem.videoBroadcast</upnp:class>\
                <res protocolInfo="http-get:*:application/x-dtcp1;DTCP1HOST=\(host);DTCP1PORT=57343;CONTENTFORMAT=&quot;video/vnd.dlna.mpeg-tts&quot;:DLNA.ORG_PN=DTCP_MPEG_TS_JP_T;DLNA.ORG_FLAGS=01110000000000000000000000000000">\
                http://\(host):\(port)/web/video/ch?\(query)&amp;quality=dr</res>\
                <upnp:channelName>\(station.name)</upnp:channelName></item>
                """
        }
        return #"<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">"#
            + items.joined() + "</DIDL-Lite>"
    }
}
