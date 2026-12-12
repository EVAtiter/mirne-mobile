import SwiftUI

/// 最初の画面の中身（macOS の主ウインドウと iPad・iPhone で共通）：登録が無ければ登録の画面、あれば主画面。
/// 保存した登録を読めなかったときは、下に知らせの帯を出す（主画面の知らせの帯と同じ形・同じ下端）。
/// OS ごとに違うのは器（`RootContainer`）と、再生の画面の開き方（`openViewer`）だけ（2026-12-12 に 2 つの写しをまとめた）
struct RootContent: View {
    @Environment(AppEnvironment.self) private var environment
    /// 主画面の文字の大きさ（視聴ウィンドウには配らない）
    @AppStorage(MainWindowSettingsKey.textSize) private var textSize = MainTextSize.initial.rawValue
    /// 再生の画面を開く（macOS は視聴ウィンドウ、iOS は全画面の重ね）
    let openViewer: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            RootContainer {
                if let services = environment.services, let channels = environment.channels, let liveStatus = environment.liveStatus {
                    // nasne を探している知らせは、主画面の知らせの帯（MainView）に出す
                    MainScreen(services: services, liveStatus: liveStatus, channels: channels, openViewer: openViewer)
                        .rootMainScreenStyle()
                } else {
                    SetupView(model: environment.makeSetupModel())
                        .rootSetupStyle()
                }
            }
            if let restoreError = environment.restoreError {
                MainNoticeBar(notices: [.error(id: "restore", restoreError)], perform: { _ in }, dismiss: { _ in })
            }
        }
        .mainTextSize(MainTextSize.saved(textSize))
    }
}
