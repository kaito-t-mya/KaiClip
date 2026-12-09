import Foundation
import Carbon

struct HistoryItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var plain: String
    var rtf: Data?
    var html: Data?
    var date = Date()
}

struct Snippet: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var content: String
}

struct SnippetFolder: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var snippets: [Snippet] = []
}

/// グローバルショートカット（Carbonのキーコードと修飾キー）
struct HotkeySpec: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32
    var display: String

    static let defaultHistory = HotkeySpec(
        keyCode: UInt32(kVK_ANSI_V),
        modifiers: UInt32(cmdKey | shiftKey),
        display: "⇧⌘V"
    )

    static let defaultSnippet = HotkeySpec(
        keyCode: UInt32(kVK_ANSI_B),
        modifiers: UInt32(cmdKey | controlKey),
        display: "⌃⌘B"
    )
}

/// Application Support/KaiClip にJSONで保存する
enum Storage {
    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("KaiClip", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func load<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        let url = directory.appendingPathComponent(name)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func save<T: Encodable>(_ value: T, to name: String) {
        let url = directory.appendingPathComponent(name)
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
