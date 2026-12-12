import SwiftUI

/// 最初の画面の器（macOS 版：器は無く、窓に直に置く）
struct RootContainer<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View { content() }
}

extension View {
    /// 主画面の飾り（macOS 版：無し）
    func rootMainScreenStyle() -> some View { self }
    /// 登録の画面の飾り（macOS 版：無し）
    func rootSetupStyle() -> some View { self }
}
