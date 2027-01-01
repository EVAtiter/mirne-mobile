import Foundation
import Testing

@Suite("開始符号の探索")
struct StartCodeTests {
    /// 1 バイトずつ比べる素直な探し方（答え合わせ用）
    private func simpleNext(_ bytes: [UInt8], from index: Int) -> Int? {
        var i = index
        while i + 2 < bytes.count {
            if bytes[i] == 0, bytes[i + 1] == 0, bytes[i + 2] == 1 { return i }
            i += 1
        }
        return nil
    }

    @Test("頭・続き・末尾・0 が続く所で見つけ、途中で切れたものは見つけない")
    func finds() {
        #expect(StartCode.next(in: [0, 0, 1], from: 0) == 0)
        #expect(StartCode.next(in: [0, 0, 0, 0, 1, 9], from: 0) == 2)
        #expect(StartCode.next(in: [0, 0, 1, 0, 0, 1], from: 3) == 3)
        #expect(StartCode.next(in: [1, 0, 1, 0, 0, 1], from: 0) == 3)
        #expect(StartCode.next(in: [5, 0, 0], from: 0) == nil)
        #expect(StartCode.next(in: [UInt8](), from: 0) == nil)
        #expect(StartCode.next(in: [0, 0, 1], from: 1) == nil)
    }

    @Test("0〜2 の並びの全部（長さ 8 まで）で、1 バイトずつ比べる探し方と同じ答え")
    func matchesSimpleSearch() {
        for length in 0...8 {
            let count = (0..<length).reduce(1) { total, _ in total * 3 }
            for seed in 0..<count {
                var rest = seed
                let bytes = (0..<length).map { _ -> UInt8 in defer { rest /= 3 }; return UInt8(rest % 3) }
                for start in 0...length where StartCode.next(in: bytes, from: start) != simpleNext(bytes, from: start) {
                    Issue.record("答えが違う：\(bytes) の \(start) から")
                }
            }
        }
    }
}
