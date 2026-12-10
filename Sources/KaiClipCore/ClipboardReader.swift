import AppKit

/// クリップボードから読み取った内容
public struct CapturedClip: Equatable {
    public var plain: String
    public var rtf: Data?
    public var html: Data?

    public init(plain: String, rtf: Data? = nil, html: Data? = nil) {
        self.plain = plain
        self.rtf = rtf
        self.html = html
    }
}

public enum ClipboardReader {
    /// 書式つきデータをこれより大きいときは保存しない（履歴ファイルが重くなるのを防ぐ）
    public static let maxFormattedBytes = 1_000_000

    static let utf16PlainType = NSPasteboard.PasteboardType("public.utf16-plain-text")
    static let flatRTFDType = NSPasteboard.PasteboardType("com.apple.flat-rtfd")

    /// クリップボードの中身を読む。文字として取り出せないとき（画像だけ等）は nil
    ///
    /// 重い処理（HTMLの解析など）は、書式なしの文字がどこにもないときだけ行う。
    public static func read(from pasteboard: NSPasteboard) -> CapturedClip? {
        let types = pasteboard.types ?? []
        if types.isEmpty { return nil }

        let rtf = pasteboard.data(forType: .rtf)
        let html = pasteboard.data(forType: .html)

        // 1. 書式なしの文字（ほとんどのアプリはこれを用意している）
        var plain = pasteboard.string(forType: .string)
        if isBlank(plain) {
            plain = pasteboard.string(forType: utf16PlainType)
        }

        // 2. 書式つきデータから文字を取り出す（軽い順）
        if isBlank(plain), let rtf {
            plain = NSAttributedString(rtf: rtf, documentAttributes: nil)?.string
        }
        if isBlank(plain) {
            let rtfd = pasteboard.data(forType: .rtfd) ?? pasteboard.data(forType: flatRTFDType)
            if let rtfd {
                plain = NSAttributedString(rtfd: rtfd, documentAttributes: nil)?.string
            }
        }
        if isBlank(plain), let html {
            plain = plainText(fromHTML: html)
        }

        // 3. ファイルをコピーしたとき（Finderなど）はパスを文字として残す
        if isBlank(plain),
           let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            plain = urls.map(\.path).joined(separator: "\n")
        }

        guard let text = plain, !isBlank(text) else { return nil }

        return CapturedClip(
            plain: text,
            rtf: capped(rtf),
            html: capped(html)
        )
    }

    /// HTMLから文字だけを取り出す（WebKitを使わない軽い方法）
    static func plainText(fromHTML data: Data) -> String? {
        guard var html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) else {
            return nil
        }
        // 改行になるタグ
        for tag in ["<br>", "<br/>", "<br />", "</p>", "</div>", "</li>", "</tr>", "</h1>", "</h2>", "</h3>"] {
            html = html.replacingOccurrences(of: tag, with: "\n", options: .caseInsensitive)
        }
        // style / script の中身は捨てる
        html = html.replacingOccurrences(of: "<(style|script)[^>]*>[\\s\\S]*?</\\1>", with: "", options: [.regularExpression, .caseInsensitive])
        // 残りのタグを消す
        html = html.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        // よく出る文字参照
        let entities = ["&nbsp;": " ", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&amp;": "&"]
        for (entity, char) in entities {
            html = html.replacingOccurrences(of: entity, with: char)
        }
        let lines = html
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    static func isBlank(_ text: String?) -> Bool {
        guard let text else { return true }
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func capped(_ data: Data?) -> Data? {
        guard let data, data.count <= maxFormattedBytes else { return nil }
        return data
    }
}
