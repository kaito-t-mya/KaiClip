import AppKit

/// クリップボードを監視して履歴に追加する
final class ClipboardMonitor {
    static let shared = ClipboardMonitor()

    private var lastChangeCount = NSPasteboard.general.changeCount
    private var timer: Timer?
    /// 中身がまだ読めなかったときの再試行回数
    private var pendingRetries = 0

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
        pendingRetries = 0
    }

    private func check() {
        let pasteboard = NSPasteboard.general
        let changeCount = pasteboard.changeCount

        if changeCount != lastChangeCount {
            lastChangeCount = changeCount
            pendingRetries = 5
        }
        guard pendingRetries > 0 else { return }

        if let bundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
           AppSettings.shared.excludedBundleIDs.contains(bundleID) {
            pendingRetries = 0
            return
        }

        guard let item = Self.readItem(from: pasteboard) else {
            // アプリによっては書き込みが少し遅れるので、何回か読み直す
            pendingRetries -= 1
            return
        }
        pendingRetries = 0
        HistoryStore.shared.add(item)
    }

    /// 書式なし・書式つき（RTF / RTFD / HTML）のどれからでもテキストを取り出す
    static func readItem(from pasteboard: NSPasteboard) -> HistoryItem? {
        let rtfData = pasteboard.data(forType: .rtf)
        let rtfdData = pasteboard.data(forType: .rtfd)
            ?? pasteboard.data(forType: NSPasteboard.PasteboardType("com.apple.flat-rtfd"))
        let htmlData = pasteboard.data(forType: .html)

        var attributed: NSAttributedString?
        if let rtfData {
            attributed = NSAttributedString(rtf: rtfData, documentAttributes: nil)
        }
        if attributed == nil, let rtfdData {
            attributed = NSAttributedString(rtfd: rtfdData, documentAttributes: nil)
        }
        if attributed == nil,
           let objects = pasteboard.readObjects(forClasses: [NSAttributedString.self], options: nil),
           let first = objects.first as? NSAttributedString {
            attributed = first
        }
        if attributed == nil, let htmlData {
            attributed = NSAttributedString(html: htmlData, documentAttributes: nil)
        }

        let plain = pasteboard.string(forType: .string)
            ?? pasteboard.string(forType: NSPasteboard.PasteboardType("public.utf16-plain-text"))
            ?? attributed?.string

        guard let text = plain,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        // 書式つきで貼るとき用に、RTFがなければ作っておく（画像入りのRTFDは重いのでRTFに変換）
        var rtf = rtfData
        if rtf == nil, let attributed, attributed.length > 0 {
            rtf = attributed.rtf(
                from: NSRange(location: 0, length: attributed.length),
                documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
            )
        }

        return HistoryItem(plain: text, rtf: rtf, html: htmlData)
    }
}
