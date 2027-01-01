import Foundation
import Synchronization
import Testing

// 情報の画面（2026-11-19 に「ホーム」から改名）。

/// 素材の WebAPI と xsrs を返す MockHTTP（本体の情報の試験と同じ組）
private func fixtureHTTP() -> MockHTTP {
    let http = MockHTTP()
    for (path, file) in [("/status/boxNameGet", "status_boxNameGet"), ("/status/softwareVersionGet", "status_softwareVersionGet"),
                         ("/status/currDateGet", "status_currDateGet"), ("/status/areaInfoGet", "status_areaInfoGet"),
                         ("/status/isFinishSetup", "status_isFinishSetup"), ("/status/updateCheck", "status_updateCheck"),
                         ("/status/HDDListGet", "status_HDDListGet"), ("/status/HDDInfoGet", "status_HDDInfoGet_id0"),
                         ("/status/liveStreamStatusListGet", "status_liveStreamStatusListGet"),
                         ("/status/recNgListGet", "status_recNgListGet"),
                         ("/recorded/recordedContentCountGet", "recorded_recordedContentCountGet"),
                         ("/recorded/recordedContentMaxCountGet", "recorded_recordedContentMaxCountGet")] {
        http.reply(path, body: NasneFixture.data("webapi/\(file).json"))
    }
    http.reply("/XSRS", method: "POST", body: NasneFixture.data("soap/title_list.xml"))
    return http
}

private func services(_ http: MockHTTP) throws -> NasneServices {
    try NasneServices.live(registration: RegisteredNasne(host: NasneFixture.host, udn: "uuid:test", friendlyName: "test",
                                                         macAddress: "00:00:5e:00:53:01"),
                           device: NasneDevice.direct(host: NasneFixture.host), client: http)
}

@MainActor
@Suite("情報の画面")
struct InfoModelTests {
    @Test("見回り：世代と状態の並びが同じなら読まず、違えば読み込み中を挟まず読み直す。読めなかった区画は今の値を残す")
    func refreshWhenSignatureChanges() async throws {
        let http = fixtureHTTP()
        let recNg = Mutex(80)
        http.respond("/status/liveStreamStatusListGet") { _ in
            MockHTTP.Reply(status: 200, body: Data(#"{"errorcode":0,"recNgList":{"generation":\#(recNg.withLock { $0 })}}"#.utf8))
        }
        let services = try services(http)
        let monitor = LiveStatusMonitor(deviceInfo: services.deviceInfo, initialLink: .online)
        let model = InfoModel(services: services, liveStatus: monitor)
        func count() -> Int { http.sentRequests.filter { $0.url?.path == "/status/recNgListGet" }.count }
        await monitor.poll()
        await model.reload()
        let loaded = try #require(model.recNg.value)
        await model.refreshIfChanged()
        #expect(count() == 1)
        recNg.withLock { $0 = 81 }
        await monitor.poll()
        http.failNext("/status/recNgListGet", count: 1)
        await model.refreshIfChanged()
        #expect(count() > 1)   // 読み直しを頼んだ（届かないときの頼み直しの回数は数えない）
        #expect(model.recNg.value == loaded)   // 読めなかったので残す
    }

    @Test("状態の区画は、見回りが読んだ集約ステータスを使い、nasne に別に頼まない（見回りが無ければ自分で読む）")
    func statusUsesMonitorReading() async throws {
        let http = fixtureHTTP()
        let services = try services(http)
        func count() -> Int { http.sentRequests.filter { $0.url?.path == "/status/liveStreamStatusListGet" }.count }
        let monitor = LiveStatusMonitor(deviceInfo: services.deviceInfo, initialLink: .online)
        await monitor.poll()
        #expect(monitor.latestStatus != nil)
        let model = InfoModel(services: services, liveStatus: monitor)
        await model.reload()
        #expect(model.status.value != nil)
        #expect(count() == 1)   // 見回りの 1 回だけ
        let alone = InfoModel(services: services)
        await alone.reload()
        #expect(alone.status.value != nil)
        #expect(count() == 2)
    }

    @Test("決まった間の読み直しは、録画の始まり・終わりで変わる世代が同じなら録画の一覧を読まず、変わったら読む。世代が読めなければいつも読む")
    func skipsRecordingListWhileUnchanged() async throws {
        let http = fixtureHTTP()
        let body = Mutex(#""recContentsList":{"generation":186},"tvTimerList":{"generation":85}"#)
        http.respond("/status/liveStreamStatusListGet") { _ in
            MockHTTP.Reply(status: 200, body: Data("{\"errorcode\":0,\(body.withLock { $0 })}".utf8))
        }
        let services = try services(http)
        let monitor = LiveStatusMonitor(deviceInfo: services.deviceInfo, initialLink: .online)
        let model = InfoModel(services: services, liveStatus: monitor)
        func count(_ path: String) -> Int { http.sentRequests.filter { $0.url?.path == path }.count }
        await monitor.poll()
        await model.reload()
        let titles = model.status.value?.recordingTitles
        #expect(titles != nil && count("/XSRS") == 1)
        await model.refreshQuietly()
        #expect(count("/XSRS") == 1)
        #expect(count("/status/HDDListGet") == 2)   // ほかの区画は読み直す
        #expect(model.status.value?.recordingTitles == titles)
        // 予約の一覧の世代（録画が始まる時刻に進む）だけが変わっても読む
        body.withLock { $0 = #""recContentsList":{"generation":186},"tvTimerList":{"generation":86}"# }
        await monitor.poll()
        await model.refreshQuietly()
        #expect(count("/XSRS") == 2)
        body.withLock { $0 = #""recContentsList":{"generation":187},"tvTimerList":{"generation":86}"# }
        await monitor.poll()
        await model.refreshQuietly()
        #expect(count("/XSRS") == 3)
        // 画面を読み込み直すときは、いつも読む
        await model.reload()
        #expect(count("/XSRS") == 4)
        body.withLock { $0 = #""tvTimerList":{"generation":86}"# }
        await monitor.poll()
        await model.refreshQuietly()
        await model.refreshQuietly()
        #expect(count("/XSRS") == 6)
    }

    @Test("4 つの区画を読み込む（版は公式の表記・地域は表に無ければ数のまま・録画中は recordingFlag から）")
    func loadsAllSections() async throws {
        let model = InfoModel(services: try services(fixtureHTTP()))
        await model.reload()
        let device = try #require(model.device.value)
        #expect(device.softwareVersion == "2.60")
        #expect(device.currentDate != nil)
        #expect(device.area == "0")          // 素材の地域は伏せて 0 にしてある（表に無いので数のまま）
        #expect(device.titleCount == 2 && device.titleMax == 3000)
        let hdds = try #require(model.hdds.value)
        #expect(!hdds.isEmpty)
        #expect(hdds.first(where: \.isConnected)?.usedFraction != nil)
        let status = try #require(model.status.value)
        #expect(status.messages.isEmpty)     // 素材の CAMsg・EMMMsg は generation だけ
        #expect(model.recNg.value?.count == 3)
        #expect(model.lastUpdated != nil && !model.isLoading)
    }

    @Test("内蔵か外付けかは id で見分け、登録されていない外付けは詳細を頼まず、つながっていない扱いにする")
    func unregisteredExternalDisk() async throws {
        let http = fixtureHTTP()
        // 内蔵（id 0）と、マウントされているが登録されていない外付け（id 1。internalFlag は名前と逆で 1）
        http.reply("/status/HDDListGet", body: Data(#"""
            {"errorcode":0,"number":2,"HDD":[{"id":0,"internalFlag":0,"mountStatus":1,"registerFlag":1},
            {"id":1,"internalFlag":1,"mountStatus":1,"registerFlag":0}]}
            """#.utf8))
        let model = InfoModel(services: try services(http))
        await model.reload()
        let hdds = try #require(model.hdds.value)
        #expect(hdds.count == 2)
        let external = try #require(hdds.first { $0.id == 1 })
        #expect(!external.isInternal && !external.isConnected && external.totalBytes == nil)
        #expect(hdds.first { $0.id == 0 }?.isInternal == true)
        // 詳細は内蔵の 1 回だけ頼む（登録されていない外付けには頼まない）
        #expect(http.sentRequests.filter { $0.url?.path == "/status/HDDInfoGet" }.count == 1)
    }

    @Test("1 つの区画が失敗しても、ほかの区画は出す")
    func oneSectionFails() async throws {
        let http = fixtureHTTP()
        http.reply("/status/recNgListGet", status: 500, body: Data())
        let model = InfoModel(services: try services(http))
        await model.reload()
        guard case .failed(let error) = model.recNg else {
            Issue.record("録画失敗の区画が失敗になっていない")
            return
        }
        #expect(error.code == "500")
        #expect(model.device.value != nil && model.hdds.value != nil && model.status.value != nil)
    }
}

@Suite("地域の名前とお知らせ")
struct AreaAndMessagesTests {
    @Test("(areaIdentifierCode, pref) の組で引き、pref だけで決まるものは pref で引く。分からなければ数のまま")
    func areaLabels() {
        #expect(AreaNames.label(areaIdentifierCode: 23, pref: 14) == "東京")
        #expect(AreaNames.label(areaIdentifierCode: 12, pref: 2) == "北海道（旭川・空知）")
        #expect(AreaNames.label(areaIdentifierCode: 99, pref: 14) == "東京")          // 組は無いが pref で決まる
        #expect(AreaNames.label(areaIdentifierCode: 99, pref: 1) == "1")              // 北海道の 1 は pref だけでは決まらない
        #expect(AreaNames.label(areaIdentifierCode: nil, pref: nil) == nil)
        #expect(AreaNames.byPair.count == 56)
    }

    @Test("CAMsg・EMMMsg の文字列を、generation を除いて入れ子までたどって集める")
    func messages() throws {
        let json = try JSONObject(data: Data(#"""
            {"errorcode":0,"CAMsg":{"generation":3,"message":"お知らせ 1"},
             "EMMMsg":{"generation":1,"items":[{"text":"お知らせ 2"},{"text":""}]},
             "EIT_PF":{"generation":2}}
            """#.utf8), source: "test")
        let status = LiveStatus(json: json)
        #expect(status.caMessages == ["お知らせ 1"])
        #expect(status.emmMessages == ["お知らせ 2"])
        #expect(LiveStatus(json: try JSONObject(data: Data(#"{"CAMsg":{"generation":1}}"#.utf8), source: "t")).caMessages.isEmpty)
    }

    @Test("B-CAS カードの差し込みの状態：0 はカードなし・1 は入っている。ほかの値と項目が無いときは分からない")
    func bcasCardInserted() throws {
        func status(_ text: String) throws -> LiveStatus {
            LiveStatus(json: try JSONObject(data: Data(text.utf8), source: "test"))
        }
        #expect(try status(#"{"errorcode":0,"BCASCardInsertStatus":{"status":0}}"#).isBCASCardInserted == false)
        #expect(try status(#"{"errorcode":0,"BCASCardInsertStatus":{"status":1}}"#).isBCASCardInserted == true)
        #expect(try status(#"{"errorcode":0,"BCASCardInsertStatus":{"status":2}}"#).isBCASCardInserted == nil)
        #expect(try status(#"{"errorcode":0,"tvTimerList":{"generation":2}}"#).isBCASCardInserted == nil)
    }
}
