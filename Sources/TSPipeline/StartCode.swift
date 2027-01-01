/// MPEG-2・H.264 の開始符号（00 00 01）の探索。映像の PES の中を読む所の全部で使う
enum StartCode {
    /// 開始符号の長さ
    static let length = 3

    /// `index` から後ろで最初の開始符号の位置（無ければ nil）。`bytes` の添字は 0 から始まること。
    /// 3 バイト目が 0 でも 1 でもなければ、そのバイトを含む所には開始符号が無いので、3 つまとめて進む
    static func next<Bytes: RandomAccessCollection<UInt8>>(in bytes: Bytes, from index: Int) -> Int? where Bytes.Index == Int {
        let end = bytes.count - length
        var i = index
        while i <= end {
            let third = bytes[i + 2]
            if third == 0 {
                i += 1
            } else if third == 1, bytes[i] == 0, bytes[i + 1] == 0 {
                return i
            } else {
                i += length
            }
        }
        return nil
    }
}
