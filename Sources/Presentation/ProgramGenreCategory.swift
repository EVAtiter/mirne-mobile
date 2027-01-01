import Foundation

/// ジャンルの大分類（ARIB STD-B10 の content_nibble_level_1）。番組表の色・番組の検索・録画の並べ替えで使う
public enum ProgramGenreCategory: UInt8, CaseIterable, Identifiable, Sendable {
    case news = 0x0
    case sports = 0x1
    case information = 0x2
    case drama = 0x3
    case music = 0x4
    case variety = 0x5
    case movie = 0x6
    case anime = 0x7
    case documentary = 0x8
    case theater = 0x9
    case hobby = 0xA
    case welfare = 0xB
    case other = 0xF

    public var id: UInt8 { rawValue }

    /// 番組のジャンルの大分類。予備（0xC・0xD）は「その他」に入れる
    public init(_ genre: ProgramGenre) {
        self = ProgramGenreCategory(rawValue: genre.major) ?? .other
    }

    /// 番組のジャンルがこの大分類か（番組の検索をジャンルで絞る。ジャンルの無い番組はどの大分類でもない）
    public func includes(_ genre: ProgramGenre?) -> Bool {
        genre.map { ProgramGenreCategory($0) == self } ?? false
    }

    /// 名前（DIDL の `upnp:genre` もこの名前で届く。2026-11-20 実機）
    public var name: String {
        switch self {
        case .news: "ニュース／報道"
        case .sports: "スポーツ"
        case .information: "情報／ワイドショー"
        case .drama: "ドラマ"
        case .music: "音楽"
        case .variety: "バラエティ"
        case .movie: "映画"
        case .anime: "アニメ／特撮"
        case .documentary: "ドキュメンタリー／教養"
        case .theater: "劇場／公演"
        case .hobby: "趣味／教育"
        case .welfare: "福祉"
        case .other: "その他"
        }
    }
}
