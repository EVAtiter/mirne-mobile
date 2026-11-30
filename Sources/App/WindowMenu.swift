import AppKit
import Observation
import os

// ウインドウのメニュー（自前）。
//
// macOS のウインドウのメニュー（SwiftUI が作り、NSApp.windowsMenu に登録するもの）には、macOS がアプリの外から
// 画面全体に表示・中央に配置・移動とサイズ変更・タイル表示・別のディスプレイへの移動などを差し込む。これらは
// アプリのプロセスからは見えず（AX で読んだときだけ出る）、設定でも外せない。中身を空にしても、差し込まれる項目と
// 窓の一覧はそのメニューに残った。視聴ウインドウは 16:9 を保つので、「画面全体に表示」では周りに余白が残り、
// 全画面と取り違えやすい。そこで macOS のウインドウのメニューを最上位から外し、このアプリに関わる項目だけの
// メニュー（AppCommands の「ウインドウ」）を代わりに置く。
//
// SwiftUI はメニューを作り直すことがあるので、メインメニューが差し替わったときと、項目が足されたときに外し直す。

/// macOS のウインドウのメニューを最上位から外し続ける
@MainActor
final class SystemWindowsMenuRemover {
    private var observers: [NSObjectProtocol] = []
    private var mainMenuObservation: NSKeyValueObservation?
    /// 外し直しを 1 回にまとめる（項目が続けて足されたとき）
    private var scheduled = false
    private let logger = Logger(subsystem: AppLog.subsystem, category: "window")

    func start() {
        guard observers.isEmpty else { return }
        observers.append(NotificationCenter.default.addObserver(forName: NSMenu.didAddItemNotification, object: nil,
                                                                queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.schedule() }
        })
        mainMenuObservation = NSApp.observe(\.mainMenu) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.schedule() }
        }
        remove()
    }

    /// メニューを組み立てている最中に手を入れないよう、次の回に外す
    private func schedule() {
        guard !scheduled else { return }
        scheduled = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.scheduled = false
                self?.remove()
            }
        }
    }

    private func remove() {
        guard let main = NSApp.mainMenu, let windows = NSApp.windowsMenu,
              let index = main.items.firstIndex(where: { $0.submenu === windows }) else { return }
        main.removeItem(at: index)
        logger.info("macOS のウインドウのメニューを外した")
    }
}

/// 自前のウインドウのメニューに並べる窓の一覧（macOS の窓の一覧の代わり）
@MainActor
@Observable
final class WindowListModel {
    struct Entry: Identifiable {
        let id: ObjectIdentifier
        let title: String
        let isKey: Bool
        let isMiniaturized: Bool
    }

    private(set) var entries: [Entry] = []
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    /// 窓の出入り・前後・しまう・題の変化で一覧を作り直す
    func start() {
        guard observers.isEmpty else { return }
        let names: [Notification.Name] = [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                                          NSWindow.willCloseNotification, NSWindow.didMiniaturizeNotification,
                                          NSWindow.didDeminiaturizeNotification, NSWindow.didUpdateNotification]
        observers = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                // 閉じる知らせは閉じる前に届くので、次の回に数え直す
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.refresh() } }
            }
        }
        refresh()
    }

    /// 一覧の窓を前に出す（しまっていれば戻す）
    func bringToFront(_ entry: Entry) {
        guard let window = Self.listedWindows().first(where: { ObjectIdentifier($0) == entry.id }) else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    /// 前にある窓をしまう（しまえない窓・全画面では何もしない）
    func miniaturizeKeyWindow() {
        guard let window = NSApp.keyWindow, window.styleMask.contains(.miniaturizable),
              !window.styleMask.contains(.fullScreen) else { return }
        window.performMiniaturize(nil)
    }

    private func refresh() {
        let next = Self.listedWindows().map { window in
            Entry(id: ObjectIdentifier(window), title: Self.title(of: window), isKey: window.isKeyWindow, isMiniaturized: window.isMiniaturized)
        }
        // didUpdate は頻繁に届くので、変わったときだけ書き換える（描き直しを起こさない）
        if next.map(\.signature) != entries.map(\.signature) { entries = next }
    }

    /// 一覧に出す名前。主ウインドウの題は開いている画面の名前（「情報」など）に変わるので、アプリの名前にする。
    /// 視聴ウインドウは場面の名前（題は空のことがある）。写真の窓はその窓の題
    private static func title(of window: NSWindow) -> String {
        switch window.identifier?.rawValue {
        case MainWindowID.main: AppInfo.name
        case ViewerWindowID.main: WindowMenuWording.viewer
        default: window.title
        }
    }

    /// 一覧に出す窓：出ていて主になれる窓と、しまった窓。パネル・メニューの窓・題の無い窓は出さない。
    /// しまった窓は `canBecomeMain` が偽になるので、その判定を飛ばす（判定していたら、しまうと一覧から消えた）。
    /// `isExcludedFromWindowsMenu` は見ない（SwiftUI の窓の一覧を空にすると、SwiftUI がどの窓にも立てる）
    private static func listedWindows() -> [NSWindow] {
        NSApp.windows.filter { window in
            !(window is NSPanel) && (window.isMiniaturized || (window.isVisible && window.canBecomeMain))
                && !title(of: window).isEmpty
        }
    }
}

private extension WindowListModel.Entry {
    /// 書き換えるかを決める比べ方
    var signature: String { "\(id.hashValue)|\(title)|\(isKey)|\(isMiniaturized)" }
}
