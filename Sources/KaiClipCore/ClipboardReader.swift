import AppKit
import UniformTypeIdentifiers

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
    /// 書式つきデータがこれより大きいときは保存しない（履歴ファイルが重くなるのを防ぐ）
    public static let maxFormattedBytes = 1_000_000

    static let utf16PlainType = NSPasteboard.PasteboardType("public.utf16-plain-text")
    static let flatRTFDType = NSPasteboard.PasteboardType("com.apple.flat-rtfd")
    static let legacyStringType = NSPasteboard.PasteboardType("NSStringPboardType")
    static let legacyURLType = NSPasteboard.PasteboardType("Apple URL pasteboard type")
    static let legacyHTMLType = NSPasteboard.PasteboardType("Apple HTML pasteboard type")
    static let webArchiveType = NSPasteboard.PasteboardType("Apple Web Archive pasteboard type")
    static let urlNameType = NSPasteboard.PasteboardType("public.url-name")

    /// クリップボードの中身を読む。文字として取り出せないとき（画像だけ等）は nil
    ///
    /// 軽い方法から順に試して、最初に文字が取れたものを使う。
    /// 重い処理（HTMLの解析など）は、それより前の方法で取れなかったときだけ行う。
    public static func read(from pasteboard: NSPasteboard) -> CapturedClip? {
        let types = pasteboard.types ?? []
        if types.isEmpty { return nil }

        let rtf = pasteboard.data(forType: .rtf)
        let html = pasteboard.data(forType: .html) ?? pasteboard.data(forType: legacyHTMLType)

        let attempts: [() -> String?] = [
            // 1. 書式なしの文字（ほとんどのアプリはこれを用意している。複数あればつなげる）
            { plainStrings(from: pasteboard) },
            { pasteboard.string(forType: utf16PlainType) },
            { pasteboard.string(forType: legacyStringType) },
            // 2. URL（Chromeの「リンクのアドレスをコピー」など）
            { urlString(from: pasteboard) },
            // 3. 書式つきデータ（軽い順）
            { rtf.flatMap { NSAttributedString(rtf: $0, documentAttributes: nil)?.string } },
            {
                let rtfd = pasteboard.data(forType: .rtfd) ?? pasteboard.data(forType: flatRTFDType)
                return rtfd.flatMap { NSAttributedString(rtfd: $0, documentAttributes: nil)?.string }
            },
            { html.flatMap { plainText(fromHTML: $0) } },
            { webArchiveHTML(from: pasteboard).flatMap { plainText(fromHTML: $0) } },
            // 4. 文字として読める形式なら何でも（JSONやMarkdownなど）
            { anyTextType(from: pasteboard) },
            // 5. ファイルのコピー（Finderなど）はファイルの場所
            { filePaths(from: pasteboard) },
        ]

        var plain: String?
        for attempt in attempts {
            if let text = attempt(), !isBlank(text) {
                plain = text
                break
            }
        }

        guard let text = plain else { return nil }
        return CapturedClip(plain: text, rtf: capped(rtf), html: capped(html))
    }

    /// 文字として読める形式が1つもなく、画像でもないとき true（記録できなかったことを知らせる用）
    public static func isUnreadableNonImage(_ pasteboard: NSPasteboard) -> Bool {
        let types = pasteboard.types ?? []
        if types.isEmpty { return false }
        let hasImage = types.contains { type in
            UTType(type.rawValue)?.conforms(to: .image) ?? false
        }
        return !hasImage && read(from: pasteboard) == nil
    }

    // MARK: - それぞれの読み方

    static func plainStrings(from pasteboard: NSPasteboard) -> String? {
        let items = pasteboard.pasteboardItems ?? []
        let strings = items.compactMap { $0.string(forType: .string) }.filter { !isBlank($0) }
        if strings.count > 1 {
            return strings.joined(separator: "\n")
        }
        return strings.first ?? pasteboard.string(forType: .string)
    }

    static func urlString(from pasteboard: NSPasteboard) -> String? {
        let items = pasteboard.pasteboardItems ?? []
        let urls = items.compactMap { $0.string(forType: .URL) }.filter { !isBlank($0) }
        if !urls.isEmpty {
            return urls.joined(separator: "\n")
        }
        if let list = pasteboard.propertyList(forType: legacyURLType) as? [Any],
           let first = list.first as? String, !isBlank(first) {
            return first
        }
        if let objects = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL],
           !objects.isEmpty {
            let webURLs = objects.filter { !$0.isFileURL }.map(\.absoluteString)
            if !webURLs.isEmpty {
                return webURLs.joined(separator: "\n")
            }
        }
        return nil
    }

    static func webArchiveHTML(from pasteboard: NSPasteboard) -> Data? {
        guard let archive = pasteboard.propertyList(forType: webArchiveType) as? [String: Any]
                ?? pasteboard.data(forType: webArchiveType).flatMap({
                    try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any]
                }),
              let main = archive["WebMainResource"] as? [String: Any],
              let data = main["WebResourceData"] as? Data else {
            return nil
        }
        return data
    }

    /// 「文字の一種」と登録されている形式なら、文字として読む
    static func anyTextType(from pasteboard: NSPasteboard) -> String? {
        for item in pasteboard.pasteboardItems ?? [] {
            for type in item.types {
                guard let utType = UTType(type.rawValue), utType.conforms(to: .text) else { continue }
                // HTML/RTFは上で読んでいるので、ここではそのまま文字にしない
                if utType.conforms(to: .html) || utType.conforms(to: .rtf) { continue }
                if let string = item.string(forType: type), !isBlank(string) {
                    return string
                }
                if let data = item.data(forType: type), let string = decodeText(data), !isBlank(string) {
                    return string
                }
            }
        }
        if let objects = pasteboard.readObjects(forClasses: [NSString.self], options: nil) as? [String],
           let first = objects.first(where: { !isBlank($0) }) {
            return first
        }
        return nil
    }

    static func filePaths(from pasteboard: NSPasteboard) -> String? {
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
              !urls.isEmpty else {
            return nil
        }
        return urls.map(\.path).joined(separator: "\n")
    }

    static func decodeText(_ data: Data) -> String? {
        String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .utf16)
            ?? String(data: data, encoding: .shiftJIS)
    }

    /// HTMLから文字だけを取り出す（WebKitを使わない軽い方法）
    static func plainText(fromHTML data: Data) -> String? {
        guard var html = decodeText(data) else { return nil }
        // 改行になるタグ
        for tag in ["<br>", "<br/>", "<br />", "</p>", "</div>", "</li>", "</tr>", "</h1>", "</h2>", "</h3>"] {
            html = html.replacingOccurrences(of: tag, with: "\n", options: .caseInsensitive)
        }
        // style / script の中身は捨てる
        html = html.replacingOccurrences(of: "<(style|script)[^>]*>[\\s\\S]*?</\\1>", with: "", options: [.regularExpression, .caseInsensitive])
        // 残りのタグを消す
        html = html.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        // よく出る文字参照（&amp; は最後に）
        for (entity, char) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&amp;", "&")] {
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
