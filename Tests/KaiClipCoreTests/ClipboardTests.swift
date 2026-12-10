import AppKit
import UniformTypeIdentifiers
import XCTest
@testable import KaiClipCore

final class ClipboardReaderTests: XCTestCase {
    private var pasteboard: NSPasteboard!

    override func setUp() {
        super.setUp()
        pasteboard = NSPasteboard(name: NSPasteboard.Name("KaiClipTest-\(UUID().uuidString)"))
        pasteboard.clearContents()
    }

    override func tearDown() {
        pasteboard.releaseGlobally()
        pasteboard = nil
        super.tearDown()
    }

    private func rtfData(_ text: String) -> Data {
        let attributed = NSAttributedString(string: text, attributes: [.font: NSFont.boldSystemFont(ofSize: 18)])
        return attributed.rtf(from: NSRange(location: 0, length: attributed.length),
                              documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])!
    }

    private func rtfdData(_ text: String) -> Data {
        let attributed = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 14)])
        return attributed.rtfd(from: NSRange(location: 0, length: attributed.length),
                               documentAttributes: [.documentType: NSAttributedString.DocumentType.rtfd])!
    }

    // MARK: 読み取り

    func testPlainText() {
        pasteboard.setString("こんにちは", forType: .string)
        XCTAssertEqual(ClipboardReader.read(from: pasteboard)?.plain, "こんにちは")
    }

    func testPlainAndRichTextKeepsBoth() {
        pasteboard.declareTypes([.string, .rtf, .html], owner: nil)
        pasteboard.setString("太字の文章", forType: .string)
        pasteboard.setData(rtfData("太字の文章"), forType: .rtf)
        pasteboard.setData(Data("<b>太字の文章</b>".utf8), forType: .html)

        let clip = ClipboardReader.read(from: pasteboard)
        XCTAssertEqual(clip?.plain, "太字の文章")
        XCTAssertNotNil(clip?.rtf)
        XCTAssertNotNil(clip?.html)
    }

    func testRTFOnly() {
        pasteboard.declareTypes([.rtf], owner: nil)
        pasteboard.setData(rtfData("RTFだけの文章"), forType: .rtf)
        XCTAssertEqual(ClipboardReader.read(from: pasteboard)?.plain.trimmingCharacters(in: .whitespacesAndNewlines), "RTFだけの文章")
    }

    func testRTFDOnly() {
        pasteboard.declareTypes([.rtfd], owner: nil)
        pasteboard.setData(rtfdData("RTFDの文章"), forType: .rtfd)
        XCTAssertEqual(ClipboardReader.read(from: pasteboard)?.plain.trimmingCharacters(in: .whitespacesAndNewlines), "RTFDの文章")
    }

    func testHTMLOnly() {
        pasteboard.declareTypes([.html], owner: nil)
        pasteboard.setData(Data("<p>1行目<br>2行目</p><p>A &amp; B</p>".utf8), forType: .html)
        XCTAssertEqual(ClipboardReader.read(from: pasteboard)?.plain, "1行目\n2行目\nA & B")
    }

    func testFileCopyKeepsPath() {
        let url = URL(fileURLWithPath: "/Applications/Safari.app")
        pasteboard.clearContents()
        pasteboard.writeObjects([url as NSURL])
        let plain = ClipboardReader.read(from: pasteboard)?.plain ?? ""
        XCTAssertTrue(plain.contains("Safari"), "got: \(plain)")
    }

    func testImageOnlyIsNotText() {
        let image = NSImage(size: NSSize(width: 4, height: 4))
        image.lockFocus()
        NSColor.red.setFill()
        NSRect(x: 0, y: 0, width: 4, height: 4).fill()
        image.unlockFocus()
        pasteboard.clearContents()
        pasteboard.writeObjects([image])
        XCTAssertNil(ClipboardReader.read(from: pasteboard))
    }

    func testBlankIsIgnored() {
        pasteboard.setString("   \n ", forType: .string)
        XCTAssertNil(ClipboardReader.read(from: pasteboard))
    }

    func testHugeFormattedDataIsDroppedButTextKept() {
        let big = Data(repeating: 65, count: ClipboardReader.maxFormattedBytes + 1)
        pasteboard.declareTypes([.string, .html], owner: nil)
        pasteboard.setString("大きいページ", forType: .string)
        pasteboard.setData(big, forType: .html)
        let clip = ClipboardReader.read(from: pasteboard)
        XCTAssertEqual(clip?.plain, "大きいページ")
        XCTAssertNil(clip?.html)
    }

    // MARK: 見張り

    func testWatcherCapturesEveryCopy() {
        let watcher = ClipboardWatcher(pasteboard: pasteboard)
        var captured: [String] = []
        watcher.onCapture = { captured.append($0.plain) }

        for i in 1...100 {
            pasteboard.clearContents()
            pasteboard.setString("コピー\(i)", forType: .string)
            watcher.poll()
        }
        XCTAssertEqual(captured, (1...100).map { "コピー\($0)" })
    }

    func testWatcherCapturesEachKindInARow() {
        let watcher = ClipboardWatcher(pasteboard: pasteboard)
        var captured: [String] = []
        watcher.onCapture = { captured.append($0.plain.trimmingCharacters(in: .whitespacesAndNewlines)) }

        pasteboard.clearContents()
        pasteboard.setString("普通", forType: .string)
        watcher.poll()

        pasteboard.declareTypes([.rtf], owner: nil)
        pasteboard.setData(rtfData("書式つき"), forType: .rtf)
        watcher.poll()

        pasteboard.declareTypes([.html], owner: nil)
        pasteboard.setData(Data("<b>ウェブ</b>".utf8), forType: .html)
        watcher.poll()

        XCTAssertEqual(captured, ["普通", "書式つき", "ウェブ"])
    }

    func testSameTextCopiedTwiceIsCapturedTwice() {
        let watcher = ClipboardWatcher(pasteboard: pasteboard)
        var count = 0
        watcher.onCapture = { _ in count += 1 }
        for _ in 0..<2 {
            pasteboard.clearContents()
            pasteboard.setString("同じ文章", forType: .string)
            watcher.poll()
        }
        XCTAssertEqual(count, 2)
    }

    func testNoChangeMeansNoDuplicate() {
        let watcher = ClipboardWatcher(pasteboard: pasteboard)
        var count = 0
        watcher.onCapture = { _ in count += 1 }
        pasteboard.clearContents()
        pasteboard.setString("1回だけ", forType: .string)
        for _ in 0..<10 { watcher.poll() }
        XCTAssertEqual(count, 1)
    }

    func testOwnWriteIsNotRecorded() {
        let watcher = ClipboardWatcher(pasteboard: pasteboard)
        var count = 0
        watcher.onCapture = { _ in count += 1 }
        pasteboard.clearContents()
        pasteboard.setString("KaiClipが貼る文字", forType: .string)
        watcher.markOwnWrite()
        watcher.poll()
        XCTAssertEqual(count, 0)

        // その後の普通のコピーは記録される
        pasteboard.clearContents()
        pasteboard.setString("次のコピー", forType: .string)
        watcher.poll()
        XCTAssertEqual(count, 1)
    }

    func testIgnoredAppIsNotRecorded() {
        let watcher = ClipboardWatcher(pasteboard: pasteboard)
        var count = 0
        watcher.onCapture = { _ in count += 1 }
        watcher.shouldIgnore = { true }
        pasteboard.clearContents()
        pasteboard.setString("除外アプリの文字", forType: .string)
        watcher.poll()
        XCTAssertEqual(count, 0)
    }

    func testRetriesUntilTextAppears() {
        let watcher = ClipboardWatcher(pasteboard: pasteboard)
        var captured: [String] = []
        watcher.onCapture = { captured.append($0.plain) }

        // 画像だけ → 記録されない
        let image = NSImage(size: NSSize(width: 2, height: 2))
        pasteboard.clearContents()
        pasteboard.writeObjects([image])
        for _ in 0..<(ClipboardWatcher.maxRetries + 2) { watcher.poll() }
        XCTAssertTrue(captured.isEmpty)

        // その後の文字のコピーはちゃんと記録される
        pasteboard.clearContents()
        pasteboard.setString("画像のあとの文字", forType: .string)
        watcher.poll()
        XCTAssertEqual(captured, ["画像のあとの文字"])
    }

    // MARK: いろいろな形式

    func testWebURLOnly() {
        pasteboard.declareTypes([.URL], owner: nil)
        pasteboard.setString("https://us02web.zoom.us/j/123456789?pwd=abc", forType: .URL)
        XCTAssertEqual(ClipboardReader.read(from: pasteboard)?.plain, "https://us02web.zoom.us/j/123456789?pwd=abc")
    }

    func testWebURLObject() {
        pasteboard.clearContents()
        pasteboard.writeObjects([NSURL(string: "https://zoom.us/j/987654321")!])
        XCTAssertEqual(ClipboardReader.read(from: pasteboard)?.plain, "https://zoom.us/j/987654321")
    }

    func testURLWithTitleKeepsURL() {
        let item = NSPasteboardItem()
        item.setString("https://meet.example.com/abc", forType: .URL)
        item.setString("会議のリンク", forType: NSPasteboard.PasteboardType("public.url-name"))
        pasteboard.clearContents()
        pasteboard.writeObjects([item])
        XCTAssertEqual(ClipboardReader.read(from: pasteboard)?.plain, "https://meet.example.com/abc")
    }

    func testLegacyAppleURLType() {
        let type = NSPasteboard.PasteboardType("Apple URL pasteboard type")
        pasteboard.declareTypes([type], owner: nil)
        pasteboard.setPropertyList(["https://zoom.us/j/111", ""], forType: type)
        XCTAssertEqual(ClipboardReader.read(from: pasteboard)?.plain, "https://zoom.us/j/111")
    }

    func testWebArchiveOnly() {
        let type = NSPasteboard.PasteboardType("Apple Web Archive pasteboard type")
        let archive: [String: Any] = [
            "WebMainResource": [
                "WebResourceData": Data("<p>Zoomミーティング<br>https://zoom.us/j/222</p>".utf8),
                "WebResourceMIMEType": "text/html",
                "WebResourceURL": "about:blank",
            ]
        ]
        pasteboard.declareTypes([type], owner: nil)
        pasteboard.setPropertyList(archive, forType: type)
        XCTAssertEqual(ClipboardReader.read(from: pasteboard)?.plain, "Zoomミーティング\nhttps://zoom.us/j/222")
    }

    func testMultipleItemsAreJoined() {
        pasteboard.clearContents()
        pasteboard.writeObjects(["1つ目" as NSString, "2つ目" as NSString])
        XCTAssertEqual(ClipboardReader.read(from: pasteboard)?.plain, "1つ目\n2つ目")
    }

    func testOtherTextTypeLikeJSON() {
        let type = NSPasteboard.PasteboardType(UTType.json.identifier)
        pasteboard.declareTypes([type], owner: nil)
        pasteboard.setData(Data(#"{"zoom":"https://zoom.us/j/333"}"#.utf8), forType: type)
        XCTAssertEqual(ClipboardReader.read(from: pasteboard)?.plain, #"{"zoom":"https://zoom.us/j/333"}"#)
    }

    func testLegacyStringType() {
        let type = NSPasteboard.PasteboardType("NSStringPboardType")
        pasteboard.declareTypes([type], owner: nil)
        pasteboard.setString("古い形式の文字", forType: type)
        XCTAssertEqual(ClipboardReader.read(from: pasteboard)?.plain, "古い形式の文字")
    }

    func testEmojiAndSymbols() {
        let text = "😀 ✅ ① ㈱ 𠮷野家 ကျေးဇူးတင်ပါတယ် \t タブ"
        pasteboard.setString(text, forType: .string)
        XCTAssertEqual(ClipboardReader.read(from: pasteboard)?.plain, text)
    }

    func testVeryLongText() {
        let text = String(repeating: "長い文章。", count: 50_000)
        pasteboard.setString(text, forType: .string)
        XCTAssertEqual(ClipboardReader.read(from: pasteboard)?.plain, text)
    }

    func testUnreadableNonImageIsReported() {
        let watcher = ClipboardWatcher(pasteboard: pasteboard)
        var reported: [String] = []
        watcher.onUnreadable = { reported = $0 }
        let type = NSPasteboard.PasteboardType("com.kaiclip.test.binary")
        pasteboard.declareTypes([type], owner: nil)
        pasteboard.setData(Data([0x00, 0x01, 0xFF]), forType: type)
        for _ in 0..<(ClipboardWatcher.maxRetries + 1) { watcher.poll() }
        XCTAssertEqual(reported, ["com.kaiclip.test.binary"])
    }

    func testImageIsNotReportedAsUnreadable() {
        let watcher = ClipboardWatcher(pasteboard: pasteboard)
        var reportedCount = 0
        watcher.onUnreadable = { _ in reportedCount += 1 }
        let image = NSImage(size: NSSize(width: 4, height: 4))
        image.lockFocus()
        NSColor.blue.setFill()
        NSRect(x: 0, y: 0, width: 4, height: 4).fill()
        image.unlockFocus()
        pasteboard.clearContents()
        pasteboard.writeObjects([image])
        for _ in 0..<(ClipboardWatcher.maxRetries + 1) { watcher.poll() }
        XCTAssertEqual(reportedCount, 0)
    }

    func testHTMLToPlain() {
        let html = "<style>p{color:red}</style><div>見出し</div><ul><li>一つ目</li><li>二つ目</li></ul>"
        XCTAssertEqual(ClipboardReader.plainText(fromHTML: Data(html.utf8)), "見出し\n一つ目\n二つ目")
    }
}
