import SwiftUI

/// mirne mobile のエントリポイント。
///
/// 主ウィンドウは、登録していなければ発見・登録の画面、登録していれば録画・予約・番組表などを中央で切り替える画面。
@main
struct MirneMobileApp: App {
    /// 終了の前の後始末。部品の組み立て（起動時の 1 か所）もこれが持つ
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private var environment: AppEnvironment { delegate.environment }

    var body: some Scene {
        Window("mirne mobile", id: MainWindowID.main) {
            RootView()
                .frame(minWidth: MainWindowLayout.minimumSize.width,
                       minHeight: MainWindowLayout.minimumSize.height)
                .environment(environment)
        }
        .defaultSize(MainWindowLayout.defaultSize)

        // 視聴ウィンドウ（映像だけ・操作部の重ね出し・16:9・全画面）
        Window(WindowMenuWording.viewer, id: ViewerWindowID.main) {
            ViewerView()
                .environment(environment)
                // 全画面を許す。ただしこれだけでは窓が「補助の窓」のままで全画面に入れなかったので、
                // 切り替える直前に ViewerView.allowFullScreen で主の窓へ書き換えている（2026-11-19）
                .windowFullScreenBehavior(.enabled)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(ViewerLayout.defaultSize)
        // 異常終了の後に起動すると、macOS の窓の復元が何も再生していない視聴ウィンドウを開いていた（2026-11-22）。
        // 視聴ウィンドウは再生を始めたときに開くものなので、復元しない
        .restorationBehavior(.disabled)
        .commands { AppCommands(environment: environment, windowList: delegate.windowList) }

        // メディア（共有フォルダー）の写真。開いたフォルダーの写真ごとに 1 つ（動画・音楽は「再生」の窓を共有する）
        WindowGroup("写真", id: MediaPhotoWindowID.main, for: MediaPhotoAlbum.self) { $album in
            if let album {
                MediaPhotoView(album: album)
            }
        }
        .defaultSize(MediaPhotoLayout.defaultSize)
        .restorationBehavior(.disabled)
    }
}

/// 主ウィンドウの中身：登録していなければ発見・登録、していれば登録した nasne の画面
struct RootView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        // 中身は iPad・iPhone と共通（`RootContent`）。再生は視聴ウィンドウで開く
        RootContent(openViewer: { openWindow(id: ViewerWindowID.main) })
        // 位置と大きさの保存と復元
        .background(WindowAccessor(beforeShown: { environment.mainWindowPlacement.conceal($0) }) {
            environment.mainWindowPlacement.attach($0)
        })
    }
}
