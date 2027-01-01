import Foundation
import Network
import os

/// nasne のアドレスの変化・ネットワークの切り替えへの追従。
///
/// 確かめるのは 3 つのとき（2026-11-21 に決めた）：起動して保存したアドレスで部品を作ったとき／ネットワークが切り替わったとき／
/// 使っている途中で頼みが届かなかったとき（`ReachabilityReportingHTTPClient` の知らせ。30 秒に 1 回まで）。帯の「探し直す」でも確かめる。
/// 確かめ方：今のアドレスへ PINVerify（状態を変えない）→ 届かなければ SSDP で記述の UDN が同じ nasne を探す（M-SEARCH、
/// 応えが無ければ知らせを最長 35 秒待つ。/24 の走査は使わない。SSDP を送れない iPad は /24 を走査して探す）→ 見つかったら、新しいアドレスで PINVerify が通るのを確かめ、
/// 保存した登録（アドレス・記述と control URL）を書き換えて部品を作り直す（再生は止め、主ウインドウは開き直す）
extension AppEnvironment {
    private var connectionLogger: Logger { Logger(subsystem: AppLog.subsystem, category: "discovery") }

    /// 今のアドレスに届くかを確かめ、届かなければ探し直す（決まりは `NasneRelocationPolicy`）
    func checkConnection(_ trigger: NasneRelocationTrigger) {
        guard let services else { return }
        let since = lastConnectionCheck.map { ContinuousClock.now - $0 }
        guard NasneRelocationPolicy.shouldCheck(trigger, isChecking: connectionCheckTask != nil, sinceLastCheck: since) else { return }
        lastConnectionCheck = .now
        let registration = services.registration
        connectionCheckTask = Task { [weak self] in
            await self?.runConnectionCheck(registration: registration, trigger: trigger)
            // 取り消されていれば、もう次の確かめに替わっているかもしれない
            if !Task.isCancelled { self?.connectionCheckTask = nil }
        }
    }

    /// 確かめている最中の仕事をやめ、つながりの表示を戻す（見る台を替える・足す・外すとき）。
    /// やめないと、前の台の結果（見つからないなど）が替えた台の表示になり、替えた台の確かめも始まらない。
    /// 取り消しも書き込みも MainActor で行うので、確かめる側は待った後に `Task.isCancelled` を見てから `connection` に書く。
    /// 確かめの仕事の中（`moveConnection`）からは呼ばない（自分を取り消すことになる）
    func cancelConnectionCheck() {
        connectionCheckTask?.cancel()
        connectionCheckTask = nil
        connection = .connected
    }

    /// ネットワークの切り替えを見張る（起動のときに 1 回）
    func startWatchingNetwork() {
        networkWatcher = NetworkPathWatcher { [weak self] in
            self?.checkConnection(.networkChange)
            // 自動の読み直しを止めていても、集約ステータスの見回りを始め直す
            self?.liveStatus?.retry()
        }
    }

    /// 「探し直す」：今のアドレスを確かめ（届かなければ探し直し）、集約ステータスの見回りも始め直す
    func retryConnection() {
        checkConnection(.manual)
        liveStatus?.retry()
    }

    /// 集約ステータスが読めた（つながった）。探し直しで見つからないままになっていたら、つながったことにする
    func noteNasneReachable() {
        if connection == .notFound { connection = .connected }
    }

    private func runConnectionCheck(registration: RegisteredNasne, trigger: NasneRelocationTrigger) async {
        let logger = connectionLogger
        let started = ContinuousClock.now
        // 今のアドレスで確かめる
        do {
            let accepted = try await setup.checkConnection.verify(registration)
            guard !Task.isCancelled else { return }
            // 拒まれた（登録が外れたなど）のはアドレスの問題ではないので、探さない
            logger.info("接続の確かめ（\(trigger.rawValue, privacy: .public)）: 今のアドレスに届いた・登録 \(accepted ? "通った" : "拒まれた", privacy: .public)")
            connection = .connected
            await refreshBoxName()
            return
        } catch where Task.isCancelled {
            return
        } catch where NasneReachability.isUnreachable(error) {
            logger.info("接続の確かめ（\(trigger.rawValue, privacy: .public)）: 今のアドレスに届かない。探し直す")
        } catch {
            logger.error("接続の確かめ（\(trigger.rawValue, privacy: .public)）: 確かめられない（\(NasneDiagnostics.summary(error), privacy: .public)）")
            connection = .connected
            return
        }
        // 記述の UDN が同じ nasne を探す
        connection = .searching
        do {
            let found = try await setup.relocate(registration.udn)
            guard !Task.isCancelled else { return }
            guard let device = found else {
                logger.info("探し直し: 見つからない・\(started.elapsedMilliseconds, privacy: .public) ms")
                connection = .notFound
                return
            }
            let moved = RegisteredNasne(host: device.host, udn: registration.udn, friendlyName: registration.friendlyName,
                                        macAddress: registration.macAddress, registeredAt: registration.registeredAt)
            let accepted = try await setup.checkConnection.verify(moved)
            guard !Task.isCancelled else { return }
            guard accepted else {
                logger.error("探し直し: 見つけた nasne で登録が通らない")
                connection = .notFound
                return
            }
            guard self.services?.registration.udn == registration.udn else { return }
            if device.host == registration.host {
                // 同じアドレスで見つかった（一時的に届かなかった）。作り直さない
                logger.info("探し直し: 同じアドレスで見つかった・\(started.elapsedMilliseconds, privacy: .public) ms")
            } else {
                try await moveConnection(to: moved, device: device)
                guard !Task.isCancelled else { return }
                logger.info("探し直し: 新しいアドレスで見つけ、登録を書き換えた・\(started.elapsedMilliseconds, privacy: .public) ms")
            }
            connection = .connected
            await refreshBoxName()
        } catch where Task.isCancelled {
            return
        } catch {
            logger.error("探し直し: 失敗（\(NasneDiagnostics.summary(error), privacy: .public)）")
            connection = .notFound
        }
    }

    /// 新しいアドレスの登録を保存し、部品を作り直す（再生は止める。主ウインドウは RootView の id が変わって開き直す）
    private func moveConnection(to registration: RegisteredNasne, device: NasneDevice) async throws {
        try store.save(registration, device: device)
        reloadRegistrations()
        try await rebuildConnection(registration: registration, device: device)
    }
}

/// ネットワークの経路の切り替えを見張る（NWPathMonitor）。
/// 使える経路ができた・使っている接続が変わったら、少し待ってから知らせる（決まりは `NasneRelocationPolicy`）
@MainActor
final class NetworkPathWatcher {
    private let monitor = NWPathMonitor()
    private var previous: NetworkPathSnapshot?
    private var settleTask: Task<Void, Never>?
    private let onChange: @MainActor () -> Void

    init(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
        monitor.pathUpdateHandler = { [weak self] path in
            let snapshot = NetworkPathSnapshot(isSatisfied: path.status == .satisfied,
                                               interfaces: path.availableInterfaces.map(\.name))
            Task { @MainActor in self?.update(snapshot) }
        }
        monitor.start(queue: DispatchQueue(label: "\(AppLog.subsystem).network-path"))
    }

    private func update(_ snapshot: NetworkPathSnapshot) {
        let shouldCheck = NasneRelocationPolicy.shouldCheckAfterPathUpdate(previous: previous, current: snapshot)
        previous = snapshot
        guard shouldCheck else { return }
        // 接続の名前は端末の事情なので数だけ書く
        Logger(subsystem: AppLog.subsystem, category: "discovery")
            .info("ネットワークが切り替わった: 接続 \(snapshot.interfaces.count, privacy: .public) 本")
        settleTask?.cancel()
        settleTask = Task { [weak self] in
            try? await Task.sleep(for: NasneRelocationPolicy.networkSettleDelay)
            guard !Task.isCancelled else { return }
            self?.onChange()
        }
    }
}
