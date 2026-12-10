import AppKit
import KaiClipCore

/// クリップボードを見張って履歴に追加する
final class ClipboardMonitor {
    static let shared = ClipboardMonitor()

    private let watcher = ClipboardWatcher(pasteboard: .general)
    private var timer: Timer?
    private var activity: NSObjectProtocol?

    /// 最後に記録できなかったコピー（中身は持たず、時刻と形式の名前だけ）
    private(set) var lastUnreadable: (date: Date, types: [String])?

    private init() {
        watcher.shouldIgnore = {
            guard let bundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else { return false }
            return AppSettings.shared.excludedBundleIDs.contains(bundleID)
        }
        watcher.onCapture = { clip in
            HistoryStore.shared.add(HistoryItem(plain: clip.plain, rtf: clip.rtf, html: clip.html))
        }
        watcher.onUnreadable = { [weak self] types in
            self?.lastUnreadable = (Date(), types)
        }
    }

    func start() {
        // macOSの省エネ機能（App Nap）でバックグラウンドの見張りが止まらないようにする
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep],
            reason: "クリップボードの履歴を記録するため"
        )

        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.watcher.poll()
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// 履歴パネルを開く直前などに、すぐ確認する（直前のコピーを取りこぼさない）
    func checkNow() {
        watcher.poll()
    }

    func clearUnreadable() {
        lastUnreadable = nil
    }

    /// KaiClip自身がクリップボードに書き込んだときは履歴に入れない
    func markOwnWrite() {
        watcher.markOwnWrite()
    }
}
