import AppKit

/// クリップボードの変化を見張って、新しくコピーされた内容を1回ずつ渡す
public final class ClipboardWatcher {
    /// 中身がすぐ読めないアプリのために読み直す回数（0.25秒ごと×8回＝約2秒）
    public static let maxRetries = 8

    public let pasteboard: NSPasteboard
    /// true を返すと記録しない（除外アプリなど）
    public var shouldIgnore: () -> Bool = { false }
    /// 新しくコピーされた内容が見つかったとき
    public var onCapture: (CapturedClip) -> Void = { _ in }
    /// 何度読み直しても文字が取れなかったとき（画像だけのコピーは除く）。中身は渡さず、形式の名前だけ
    public var onUnreadable: ([String]) -> Void = { _ in }

    public private(set) var lastChangeCount: Int
    private var pendingRetries = 0
    private var isPolling = false

    public init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
        self.lastChangeCount = pasteboard.changeCount
    }

    /// KaiClip自身が書き込んだ内容は記録しない
    public func markOwnWrite() {
        lastChangeCount = pasteboard.changeCount
        pendingRetries = 0
    }

    /// クリップボードを確認する。新しく記録したら、その内容を返す
    @discardableResult
    public func poll() -> CapturedClip? {
        // 読み取り中にもう一度呼ばれても二重に処理しない
        guard !isPolling else { return nil }
        isPolling = true
        defer { isPolling = false }

        let changeCount = pasteboard.changeCount
        if changeCount != lastChangeCount {
            lastChangeCount = changeCount
            pendingRetries = Self.maxRetries
        }
        guard pendingRetries > 0 else { return nil }

        if shouldIgnore() {
            pendingRetries = 0
            return nil
        }

        guard let clip = ClipboardReader.read(from: pasteboard) else {
            pendingRetries -= 1
            if pendingRetries == 0, ClipboardReader.isUnreadableNonImage(pasteboard) {
                onUnreadable((pasteboard.types ?? []).map(\.rawValue))
            }
            return nil
        }

        // 読んでいる間に次のコピーが来ていたら、次の確認で新しい方を読む
        if pasteboard.changeCount != changeCount {
            return nil
        }

        pendingRetries = 0
        onCapture(clip)
        return clip
    }
}
