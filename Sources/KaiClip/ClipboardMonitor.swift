import AppKit

/// クリップボードを監視して履歴に追加する
final class ClipboardMonitor {
    static let shared = ClipboardMonitor()

    private var lastChangeCount = NSPasteboard.general.changeCount
    private var timer: Timer?

    func start() {
        let timer = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in
            self?.check()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// KaiClip自身がクリップボードに書き込んだときは履歴に入れない
    func markOwnWrite() {
        lastChangeCount = NSPasteboard.general.changeCount
    }

    private func check() {
        let pasteboard = NSPasteboard.general
        guard pasteboard.changeCount != lastChangeCount else { return }
        lastChangeCount = pasteboard.changeCount

        if let bundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
           AppSettings.shared.excludedBundleIDs.contains(bundleID) {
            return
        }

        guard let text = pasteboard.string(forType: .string),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }

        let item = HistoryItem(
            plain: text,
            rtf: pasteboard.data(forType: .rtf),
            html: pasteboard.data(forType: .html)
        )
        HistoryStore.shared.add(item)
    }
}
