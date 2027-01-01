import SwiftUI

/// 番組表で、番組の欄をジャンルの色でどう示すか。
enum GuideGenreStyle: String, CaseIterable, Codable, Identifiable {
    /// 欄の左端に色の帯
    case stripe
    /// 欄の背景を淡い色で塗る
    case background
    /// 帯と背景の両方
    case both
    /// 使わない
    case none

    var id: String { rawValue }

    var label: LocalizedStringKey {
        switch self {
        case .stripe: "左端に色の帯"
        case .background: "背景を塗る"
        case .both: "帯と背景の両方"
        case .none: "使わない"
        }
    }

    var showsStripe: Bool { self == .stripe || self == .both }
    var paintsBackground: Bool { self == .background || self == .both }
}

/// 番組表の色の決まり
enum GuideGenreLayout {
    /// 左端の色の帯の幅
    static let stripeWidth: CGFloat = 4
    /// 背景を塗るときに放送中の番組を囲む枠の太さ。色は帯と同じジャンルの色にする（帯が枠の左の辺に重なる）。
    /// 帯と同じ 4pt では表の中で太すぎたので、帯より細くした
    static let onAirOutlineWidth: CGFloat = 2
    /// 背景を塗るときの濃さ（ライト・ダークのどちらでも文字が読める淡さ）
    static let backgroundOpacity: Double = 0.22
}

extension ProgramGenreCategory {
    /// 既定の色（sRGB の 16 進）。色相が隣り合うジャンルどうしで紛れないように選んだ
    var defaultHex: String {
        switch self {
        case .news: "#3B82F6"
        case .sports: "#22A355"
        case .information: "#F59E0B"
        case .drama: "#DC2626"
        case .music: "#EC4899"
        case .variety: "#F97316"
        case .movie: "#6366F1"
        case .anime: "#06B6D4"
        case .documentary: "#65A30D"
        case .theater: "#B45309"
        case .hobby: "#14B8A6"
        case .welfare: "#78716C"
        case .other: "#9CA3AF"
        }
    }
}

/// ジャンルの色を前もって作った表。番組の欄ごとに色の文字列を読み直さないよう、番組表を描くたびに 1 回だけ作って配る。
struct GuideGenrePalette: Equatable {
    private let colors: [ProgramGenreCategory: Color]

    init() {
        colors = Dictionary(uniqueKeysWithValues: ProgramGenreCategory.allCases.map { ($0, Color(hex: $0.defaultHex) ?? .gray) })
    }

    /// 番組のジャンルの色
    func color(for genre: ProgramGenre) -> Color? {
        colors[ProgramGenreCategory(genre)]
    }
}

extension Color {
    /// 「#RRGGBB」から（sRGB）
    init?(hex: String) {
        let digits = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        self.init(.sRGB, red: Double(value >> 16 & 0xFF) / 255, green: Double(value >> 8 & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
}
