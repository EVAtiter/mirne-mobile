import Foundation

// BS・110 度 CS の番組表を作る前に、この nasne が衛星を受信しているかを読み取りだけで確かめる。
//
//   mirne-mobile-probe satellite --host <nasne> [--epg]
//
// 測るもの（どれも読み取り。受信は始めず、nasne の状態は変えない）：
// 1. 帯域ごとの版数表（`status/EPGVersionInfoGet`）：大きさ・見出しの件数・flags の内訳・版数の並びのうち 0xFF でないバイトの数。
//    衛星を受信していない個体では、版数がすべて 0xFF（EIT が一度も溜まっていない）
// 2. 帯域ごとの局の一覧（`channelListGet`）の件数と serviceType の内訳
// 3. `--epg` を付けたとき：BS の版数表で版数のある局のうち、局の一覧の serviceType 1 と一致する最初の 1 局だけ EPGGet を送り、
//    返るか（200 か誤りか）とセクションの数を見る
//
// 出力は件数・形だけ。アドレス・局名・番組名・ID の値は出さない。

enum SatelliteCommand {
    /// 放送の種類（nasne の broadcastingType）
    static let bands: [(name: String, type: Int)] = [("地上", 2), ("BS", 3), ("CS", 4)]
    /// 版数のブロックの頭の「日数」（u32 LE）の長さ。残りが版数の並び
    static let blockDaysSize = 4

    static func run() async throws {
        let (_, registration) = try await connect(requiredHost())
        let transport = WebAPITransport(host: registration.host, client: client)
        let guide = WebAPIProgramGuideService(transport: transport, tokens: try registration.tokenProvider())
        let info = WebAPIDeviceInfoService(transport: transport)

        var bsTable: Data?
        var bsChannels: [Channel] = []
        for band in bands {
            say("")
            say("── \(band.name)（broadcastingType \(band.type)）──")
            do {
                let channels = try await info.channels(broadcastingType: band.type)
                let types = Dictionary(grouping: channels, by: \.serviceType).map { "\($0.key): \($0.value.count)" }.sorted()
                say("局の一覧: \(channels.count) 件（serviceType \(types.joined(separator: "・"))）")
                // テレビのサービスのチャンネル番号の範囲と重なり（並べ方を決めるため。番号は局名ではない）
                let numbers = channels.filter { $0.serviceType == Channel.televisionServiceType }.map(\.channelNumber)
                if let low = numbers.min(), let high = numbers.max() {
                    say("テレビのサービスのチャンネル番号: \(low)〜\(high)・重なり \(numbers.count - Set(numbers).count) 件・リモコンキーのある局 \(channels.filter { $0.remoteControlKey != nil }.count) 件")
                }
                if band.type == BroadcastingType.bs { bsChannels = channels }
            } catch {
                say("局の一覧: 取れなかった（\(summary(error))）")
            }
            do {
                let table = try await guide.versionTable(broadcastingType: band.type)
                if band.type == BroadcastingType.bs { bsTable = table }
                describe(table)
            } catch {
                say("版数表: 取れなかった（\(summary(error))）")
            }
        }

        guard flag("--epg") else { return }
        say("")
        say("── BS の EPGGet（1 局だけ）──")
        guard let bsTable else { say("BS の版数表が無いので送らない"); return }
        let television = Set(bsChannels.filter { $0.serviceType == Channel.televisionServiceType }
            .map { [$0.networkID, $0.transportStreamID, $0.serviceID] })
        let services = EPGFormat.services(inVersionTable: bsTable)
        guard let target = services.first(where: { television.contains([$0.networkID, $0.transportStreamID, $0.serviceID]) }) else {
            say("版数表の局（今の読み方で \(services.count) 件）に、局の一覧の serviceType 1 と一致するものが無いので送らない")
            return
        }
        say("今の読み方で版数表の局 \(services.count) 件・serviceType 1 と一致した最初の局に送る")
        do {
            let result = try await guide.fetch(versionTable: EPGFormat.versionTable(bsTable, keeping: [target.key]),
                                              broadcastingType: BroadcastingType.bs)
            let events = result.sections.flatMap(\.events)
            let tableIDs = Set(result.sections.map { String(format: "0x%02x", $0.tableID) }).sorted()
            say("EPGGet: 返った。応答 \(result.responseBytes) バイト・セクション \(result.sections.count) 件（table_id \(tableIDs.joined(separator: "・"))）・番組 \(events.count) 件")
        } catch {
            say("EPGGet: 誤り（\(summary(error))）")
        }
    }

    /// 版数表の形を数える（今の読み方〔知らない flags で止まる〕と、末尾までの読み方の両方）。
    /// 末尾までの数え方は知らない flags でも進む計測のためだけの歩き方なので、アプリの読み方（`EPGFormat.versionRecords`）とは別に持つ
    static func describe(_ table: Data) {
        let bytes = [UInt8](table)
        guard bytes.count >= EPGFormat.versionTableHeaderSize else {
            say("版数表: \(bytes.count) バイト（見出しより短い）")
            return
        }
        let count = Int(u16(bytes, EPGFormat.versionTableCountOffset))
        // 見出しの頭 8 バイト（世代のタイムスタンプなど。番組の中身ではない）
        let head = bytes[0..<EPGFormat.versionTableCountOffset].map { String(format: "%02x", $0) }.joined()
        say("版数表: \(bytes.count) バイト・見出しの件数 \(count)・見出しの頭 \(head)")
        var offset = EPGFormat.versionTableHeaderSize
        var flagsCount: [UInt16: Int] = [:]
        var records = 0
        var versionBytes = 0
        var setVersionBytes = 0
        var unknownAt: Int?
        while offset + EPGFormat.versionTableRecordHeaderSize <= bytes.count {
            let flags = u16(bytes, offset + 6)
            flagsCount[flags, default: 0] += 1
            records += 1
            let known = flags & ~(EPGFormat.versionTableBasicFlag | EPGFormat.versionTableExtendedFlag) == 0
            if !known, unknownAt == nil { unknownAt = records }
            // 知らない flags は、基本・拡張のビットだけでブロックの数を見込んで進む（末尾まで数えるため）
            let blocks = (flags & EPGFormat.versionTableBasicFlag != 0 ? 1 : 0) + (flags & EPGFormat.versionTableExtendedFlag != 0 ? 1 : 0)
            let length = EPGFormat.versionTableRecordHeaderSize + EPGFormat.versionTableBlockSize * blocks
            guard offset + length <= bytes.count else { break }
            for block in 0..<blocks {
                let start = offset + EPGFormat.versionTableRecordHeaderSize + EPGFormat.versionTableBlockSize * block + blockDaysSize
                let end = offset + EPGFormat.versionTableRecordHeaderSize + EPGFormat.versionTableBlockSize * (block + 1)
                versionBytes += end - start
                setVersionBytes += bytes[start..<end].filter { $0 != 0xFF }.count
            }
            offset += length
        }
        let flagsText = flagsCount.sorted { $0.key > $1.key }.map { String(format: "0x%04x", $0.key) + ": \($0.value)" }
        say("末尾までのレコード \(records) 件（flags \(flagsText.joined(separator: "・"))）・読み残し \(bytes.count - offset) バイト")
        say("知らない flags の最初: \(unknownAt.map { "\($0) 件目" } ?? "無し")・今の読み方で取れる局 \(EPGFormat.services(inVersionTable: table).count) 件")
        say("版数のバイト \(versionBytes)・うち 0xFF でない \(setVersionBytes)（0 なら EIT が溜まっていない＝受信していない見込み）")
    }

    static func u16(_ bytes: [UInt8], _ offset: Int) -> UInt16 {
        UInt16(bytes[offset]) << 8 | UInt16(bytes[offset + 1])
    }

    /// 誤りの要約（分類だけ。URL を含みうる詳細は出さない）
    static func summary(_ error: any Error) -> String {
        if let error = error as? NasneError { return "\(error.category)" }
        return String(describing: type(of: error))
    }
}
