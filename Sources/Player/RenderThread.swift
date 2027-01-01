import Foundation
import os
import QuartzCore

/// 描画専用のスレッド。run loop を回し続け、`perform` で渡した処理を渡した順に行う
/// （表示のタイミングのコールバックも、この run loop で受け取る）
final class RenderThread: @unchecked Sendable {
    private let runLoop: CFRunLoop
    private let stopped = OSAllocatedUnfairLock(initialState: false)

    init(name: String) {
        let ready = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var started: CFRunLoop?
        let stopped = self.stopped
        let thread = Thread {
            started = CFRunLoopGetCurrent()
            // 処理が何も無い間も run loop が戻らないよう、ポートを 1 つ置いておく
            RunLoop.current.add(NSMachPort(), forMode: .default)
            ready.signal()
            while !stopped.withLock({ $0 }) {
                _ = RunLoop.current.run(mode: .default, before: .distantFuture)
            }
        }
        thread.name = name
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        runLoop = started!
    }

    /// 今のスレッドが描画のスレッドか
    var isCurrent: Bool { CFRunLoopGetCurrent() === runLoop }

    /// 描画のスレッドで行う（渡した順に）
    func perform(_ work: @escaping @Sendable () -> Void) {
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.defaultMode.rawValue, work)
        CFRunLoopWakeUp(runLoop)
    }

    func stop() {
        stopped.withLock { $0 = true }
        // CFRunLoopStop はほかのスレッドから呼んでよい
        CFRunLoopStop(runLoop)
    }
}
