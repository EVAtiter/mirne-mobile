import SwiftUI

/// iOS 版（iPad・iPhone）の入口。部品の組み立て（`AppEnvironment`）は macOS 版と共通で、ここで 1 回だけ作る
@main
struct MirneMobileiOSApp: App {
    @State private var environment = AppEnvironment.live()

    var body: some Scene {
        WindowGroup {
            IPadRootView()
                .environment(environment)
        }
        // メニューバー（iPadOS 26 から）とキーボードのショートカット：主画面の操作だけ
        .commands { IPadCommands(environment: environment) }
    }
}

/// 最初の画面：登録が無ければ登録の画面、あれば主画面（macOS の主ウインドウと同じ形）
struct IPadRootView: View {
    @Environment(AppEnvironment.self) private var environment
    /// 再生の画面を出しているか（主画面の上に全画面で重ねる）
    @State private var showsViewer = false

    var body: some View {
        // 中身は macOS の主ウインドウと共通（`RootContent`）。再生は主画面の上に全画面で重ねる
        RootContent(openViewer: { showsViewer = true })
        // 再生の画面（閉じると再生を終える。macOS で視聴ウィンドウを閉じたときと同じ）
        .fullScreenCover(isPresented: $showsViewer) {
            ViewerView { showsViewer = false }
                .environment(environment)
        }
    }
}
