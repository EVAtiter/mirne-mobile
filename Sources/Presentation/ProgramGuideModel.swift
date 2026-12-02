import CryptoKit
import Foundation
import Observation
import os

// 番組表の取り直し。
//
// 版数表（`status/EPGVersionInfoGet`）を読み、前に取ったときの版数表と同じなら EPGGet を送らない。
// 違えば EPGGet を送り、セクションを EPGStore（mirne から写したもの）に入れる。
// 取り直しの時機（起動したとき・番組表を開いたとき・手動）は呼び出し側が決め、ここは `refresh()` だけを持つ。
// AppKit・SwiftUI に依存させない。

/// 前に取ったときの版数表の控え（版数表の SHA-256 の 16 進）。番組表と一緒に消す
public protocol ProgramGuideVersionStore: Sendable {
    func load() -> String?
    func save(_ digest: String) throws
    func delete() throws
}

/// 番組表の隣のファイルに置く控え（`epg.version`）
public struct FileProgramGuideVersionStore: ProgramGuideVersionStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func load() -> String? {
        (try? String(contentsOf: fileURL, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func save(_ digest: String) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(digest.utf8).write(to: fileURL, options: .atomic)
    }

    public func delete() throws {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        try FileManager.default.removeItem(at: fileURL)
    }
}

/// 試験とプレビュー用の控え
public final class MemoryProgramGuideVersionStore: ProgramGuideVersionStore, @unchecked Sendable {
    private let lock = NSLock()
    private var digest: String?

    public init(digest: String? = nil) {
        self.digest = digest
    }

    public func load() -> String? { lock.withLock { digest } }
    public func save(_ digest: String) throws { lock.withLock { self.digest = digest } }
    public func delete() throws { lock.withLock { digest = nil } }
}

/// この Mac に置く番組表のファイル（登録を外したら全部消す）
public enum ProgramGuideFiles {
    /// 台ごとのフォルダーを入れるフォルダーの名前
    static let nasneFolderName = "nasne"
    /// 番組表のファイルの名前
    static let storeFileName = "epg.sqlite"

    /// 1.6 までの番組表（`~/Library/Application Support/mirne-mobile/epg.sqlite`。登録は 1 台だけだった）
    public static func legacyStoreURL() throws -> URL { try EPGStore.defaultFileURL() }

    /// 台ごとの番組表（`~/Library/Application Support/mirne-mobile/nasne/<台の鍵>/epg.sqlite`。局のロゴも同じファイル）。
    /// 番組の版数表と局のロゴは nasne ごとなので、同じ地域の 2 台でも分けて持つ（2026-11-25 に決めた）
    public static func storeURL(for key: String) throws -> URL {
        try legacyStoreURL().deletingLastPathComponent()
            .appendingPathComponent(nasneFolderName, isDirectory: true)
            .appendingPathComponent(folderName(for: key), isDirectory: true)
            .appendingPathComponent(storeFileName)
    }

    /// 台の鍵（UDN）をフォルダーの名前にする（英数と `-` `_` `.` のほかは `_` にする）
    static func folderName(for key: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        let name = String(String.UnicodeScalarView(key.unicodeScalars.map { allowed.contains($0) && $0.isASCII ? $0 : "_" }))
        return name.isEmpty || name.allSatisfy({ $0 == "." }) ? "_" : name
    }

    /// 版数表の控え（番組表の隣。地上は `epg.version`、BS は `epg.bs.version`。番組表のファイルは同じ）
    public static func versionURL(storeURL: URL, broadcastingType: Int = BroadcastingType.terrestrial) -> URL {
        let name = broadcastingType == BroadcastingType.terrestrial ? "epg.version" : "epg.\(bandFileTag(broadcastingType)).version"
        return storeURL.deletingLastPathComponent().appendingPathComponent(name)
    }

    /// 控えのファイルの名前に入れる放送の種類
    static func bandFileTag(_ broadcastingType: Int) -> String {
        broadcastingType == BroadcastingType.bs ? "bs" : "type\(broadcastingType)"
    }

    /// 番組表を取り直す放送の種類（控えのファイルを消すときに数える）
    static let guideBands = [BroadcastingType.terrestrial, BroadcastingType.bs, BroadcastingType.cs]

    /// 本体・隣のファイル・版数表の控えのパス
    static func paths(storeURL: URL) -> [String] {
        SQLiteFiles.paths(of: storeURL) + guideBands.map { versionURL(storeURL: storeURL, broadcastingType: $0).path }
    }

    /// 1.6 までの番組表があり、台の番組表がまだ無ければ、台のフォルダーへ移す（取り直さずに済む）。
    /// 移せないものがあれば残りを移さずにやめる（台の番組表は空から取り直す）
    public static func moveLegacy(from legacyURL: URL, to storeURL: URL) {
        let manager = FileManager.default
        guard manager.fileExists(atPath: legacyURL.path), !manager.fileExists(atPath: storeURL.path) else { return }
        do {
            try manager.createDirectory(at: storeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            for (from, to) in zip(paths(storeURL: legacyURL), paths(storeURL: storeURL)) where manager.fileExists(atPath: from) {
                try manager.moveItem(atPath: from, toPath: to)
            }
        } catch {
            Logger(subsystem: AppLog.subsystem, category: "epg")
                .error("前の版の番組表を移せない: \(NasneDiagnostics.summary(error), privacy: .public)")
        }
    }

    /// 番組表と、その隣のファイル（SQLite が書き込みの途中に作るもの）と、版数表の控えを消す。無いものは飛ばす。
    /// 台のフォルダーが空になれば、フォルダーも消す
    public static func delete(storeURL: URL) throws {
        for path in paths(storeURL: storeURL) where FileManager.default.fileExists(atPath: path) {
            try FileManager.default.removeItem(atPath: path)
        }
        let folder = storeURL.deletingLastPathComponent()
        if folder.deletingLastPathComponent().lastPathComponent == nasneFolderName,
           (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.isEmpty == true {
            try FileManager.default.removeItem(at: folder)
        }
    }
}

/// 番組表の取り直しの状態
public enum ProgramGuideRefreshState: Sendable, Equatable {
    case idle
    /// 版数表を読んでいる
    case checking
    /// EPGGet を送って、番組表に入れている
    case fetching
    /// 取り直した（`changed` が false なら、版数表が同じで EPGGet を送らなかった）
    case updated(at: Date, changed: Bool)
    case failed(ErrorPresentation)

    public var isRunning: Bool {
        self == .checking || self == .fetching
    }
}

#if DEBUG
/// EPGGet を送って番組表を書き換えた取り直し（非機能要件の計測。開発用のビルドだけ）
public struct ProgramGuideChangedFetch: Sendable, Equatable {
    /// 書き換えた後の `ProgramGuideModel.revision`
    public let revision: Int
    /// 取り直しを始めた時刻（版数表を読む前）
    public let startedAt: ContinuousClock.Instant
    /// 取り直しを始めてから番組表に書き終えるまで
    public let fetchMilliseconds: Int
}
#endif

/// 番組表の取り直しのモデル
@MainActor
@Observable
public final class ProgramGuideModel {
    public private(set) var state = ProgramGuideRefreshState.idle
    /// 番組表に書き込んだ回数（画面はこれが変わったら読み直す）
    public private(set) var revision = 0
    /// 番組表（画面はここから番組を読む。地上と BS で同じファイル）
    public let store: EPGStore
    /// 放送の種類（地上・BS）
    public let broadcastingType: Int
    /// この nasne がこの放送の種類の番組表を受信しているか（衛星だけ。版数表の版数が全部 0xFF なら受信していない）。
    /// 版数表を読むまでは nil。地上はいつも true
    public private(set) var receivesBroadcast: Bool?
    #if DEBUG
    /// 最後に EPGGet を送って番組表を書き換えた取り直し（非機能要件の計測。画面が表を出すまでの時間を測る起点。開発用のビルドだけ）
    @ObservationIgnored public private(set) var lastChangedFetch: ProgramGuideChangedFetch?
    #endif

    private let service: any ProgramGuideService
    private let versions: any ProgramGuideVersionStore
    /// 集約ステータスの見回り（つながっていない間は取り直さない。無ければいつでも取り直す）
    private let link: LiveStatusMonitor?
    private let now: @Sendable () -> Date
    /// 衛星の版数表を絞る局（局の一覧の、EPGGet に頼むサービス。`Channel.requestsSatelliteProgramGuide`）。読めなければ nil（取り直しを失敗にする）
    private let requestedServices: (@MainActor () async -> Set<EPGStore.ServiceKey>?)?
    @ObservationIgnored private var running: Task<Void, Never>?
    private static let logger = Logger(subsystem: AppLog.subsystem, category: "epg")

    /// `requestedServices` は衛星のときに要る（版数表を局の一覧の、EPGGet に頼むサービスに絞る）
    public init(service: any ProgramGuideService, store: EPGStore, versions: any ProgramGuideVersionStore,
                link: LiveStatusMonitor? = nil, broadcastingType: Int = BroadcastingType.terrestrial,
                requestedServices: (@MainActor () async -> Set<EPGStore.ServiceKey>?)? = nil,
                now: @escaping @Sendable () -> Date = Date.init) {
        self.service = service
        self.store = store
        self.versions = versions
        self.link = link
        self.broadcastingType = broadcastingType
        self.requestedServices = requestedServices
        receivesBroadcast = broadcastingType == BroadcastingType.terrestrial ? true : nil
        self.now = now
    }

    /// 衛星か（受信しているかを版数表で見る・局の一覧で絞る・他 TS の番組表も入れる）
    private var isSatellite: Bool { BroadcastingType.isSatellite(broadcastingType) }

    /// 取り直す。版数表が前と同じで、番組表に番組があれば EPGGet を送らない。
    /// 取り直している間にもう一度呼ばれたら、同じ取り直しが終わるのを待つ（二重に送らない）
    public func refresh() async {
        await refresh(quietly: false)
    }

    /// 開いている間の見回りからの取り直し。版数表を読んでいる・取り直している間も状態を変えず（知らせの帯に「更新しています」を出さない）、
    /// 取り直せなかったときは前の状態を残す（誤りを出さない。次の見回りでもう一度）
    public func refreshQuietly() async {
        await refresh(quietly: true)
    }

    private func refresh(quietly: Bool) async {
        guard link.allowsNasneRequests else { return }
        if let running {
            await running.value
            return
        }
        let task = Task { await perform(quietly: quietly) }
        running = task
        await task.value
        running = nil
    }

    /// 取り直しが終わるのを待ち、番組表への書き込みも済ませる（登録を外す前）
    public func finish() async {
        await running?.value
        await store.flushed()
    }

    /// 取り直しを取り消してから終える（nasne のアドレスが変わって作り直すとき。古いアドレスへの頼み直しを待たない）
    public func cancelAndFinish() async {
        running?.cancel()
        await finish()
    }

    private func perform(quietly: Bool) async {
        let started = ContinuousClock.now
        let previous = state
        if !quietly { state = .checking }
        do {
            var table = try await service.versionTable(broadcastingType: broadcastingType)
            if isSatellite {
                let receives = EPGFormat.hasReceivedVersions(inVersionTable: table)
                receivesBroadcast = receives
                guard receives else {
                    if !quietly { state = .updated(at: now(), changed: false) }
                    Self.logger.info("番組表（種類 \(self.broadcastingType, privacy: .public)）: 版数表に版数が無い（受信していない）ので取らない")
                    return
                }
                guard let keys = await requestedServices?() else {
                    throw NasneError.parse("epg", "局の一覧が読めないので、衛星の版数表を絞れない")
                }
                table = EPGFormat.versionTable(table, keeping: keys)
            }
            let digest = Self.digest(table)
            // 版数表の局のうち、番組表を持っている局の数（地上と BS は同じファイルなので、この版数表の局で数える）
            let tableServices = Set(EPGFormat.services(inVersionTable: table).map(\.key))
            let stored = store.storedServices().filter {
                tableServices.contains(EPGStore.ServiceKey(networkID: $0.networkID, transportStreamID: $0.transportStreamID, serviceID: $0.serviceID))
            }.count
            if digest == versions.load(), stored > 0 {
                if !quietly { state = .updated(at: now(), changed: false) }
                Self.logger.info("番組表: 版数表が前と同じなので取り直さない（\(table.count, privacy: .public) バイト・保存したサービス \(stored, privacy: .public) 件）")
                return
            }
            if !quietly { state = .fetching }
            let result = try await service.fetch(versionTable: table, broadcastingType: broadcastingType)
            store.save(result.sections, receivedAt: now(), includesOtherTransportStreams: isSatellite)
            await store.flushed()
            try versions.save(digest)
            revision += 1
            #if DEBUG
            lastChangedFetch = ProgramGuideChangedFetch(revision: revision, startedAt: started,
                                                        fetchMilliseconds: started.elapsedMilliseconds)
            #endif
            state = .updated(at: now(), changed: true)
            Self.logger.info("番組表: 取り直した（サービス \(result.serviceCount, privacy: .public) 件・セクション \(result.sections.count, privacy: .public) 件・応答 \(result.responseBytes, privacy: .public) バイト・\(started.elapsedMilliseconds, privacy: .public) ms）")
        } catch {
            state = quietly ? previous : .failed(ErrorText.present(error))
            Self.logger.error("番組表: 取り直せなかった（\(NasneDiagnostics.summary(error), privacy: .public)）")
        }
    }

    /// 版数表の要約（SHA-256 の 16 進）
    /// 版数表の読み方の版。控えの値の頭に付け、読み方を変えたら上げて、版数表が前と同じでも一度取り直させる。
    /// 2：flags でレコードの長さが変わる読み方にした（2026-11-21。前の読み方では地上の 7 局を読んでいなかった）
    static let versionTableReadingRevision = 2

    static func digest(_ table: Data) -> String {
        "r\(versionTableReadingRevision):" + SHA256.hash(data: table).map { String(format: "%02x", $0) }.joined()
    }
}

/// 番組表の画面を開いている間の見回り（体感の値）
public enum ProgramGuideRefreshTiming {
    /// 版数表を読む間（版数表は約 4 KB。前と同じなら EPGGet を送らない）
    public static let checkInterval: Duration = .seconds(60)
}
