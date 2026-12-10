import Foundation
import Combine

/// 設定（UserDefaults）
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let defaults = UserDefaults.standard

    @Published var historyLimit: Int {
        didSet {
            defaults.set(historyLimit, forKey: "historyLimit")
            HistoryStore.shared.trim()
        }
    }

    @Published var excludedBundleIDs: [String] {
        didSet { defaults.set(excludedBundleIDs, forKey: "excludedBundleIDs") }
    }

    /// 新しい版を自動で確認する
    @Published var autoCheckUpdates: Bool {
        didSet { defaults.set(autoCheckUpdates, forKey: "autoCheckUpdates") }
    }

    /// 試作版も受け取る（テストする人向け）
    @Published var receiveBeta: Bool {
        didSet { defaults.set(receiveBeta, forKey: "receiveBeta") }
    }

    @Published var historyHotkey: HotkeySpec {
        didSet {
            saveHotkey(historyHotkey, key: "historyHotkey")
            HotkeyManager.shared.reloadAll()
        }
    }

    @Published var snippetHotkey: HotkeySpec {
        didSet {
            saveHotkey(snippetHotkey, key: "snippetHotkey")
            HotkeyManager.shared.reloadAll()
        }
    }

    private init() {
        let stored = UserDefaults.standard
        let limit = stored.integer(forKey: "historyLimit")
        historyLimit = limit > 0 ? limit : 50
        excludedBundleIDs = stored.stringArray(forKey: "excludedBundleIDs") ?? []
        autoCheckUpdates = stored.object(forKey: "autoCheckUpdates") as? Bool ?? true
        receiveBeta = stored.bool(forKey: "receiveBeta")
        historyHotkey = AppSettings.loadHotkey(key: "historyHotkey") ?? .defaultHistory
        snippetHotkey = AppSettings.loadHotkey(key: "snippetHotkey") ?? .defaultSnippet
    }

    private func saveHotkey(_ spec: HotkeySpec, key: String) {
        if let data = try? JSONEncoder().encode(spec) {
            defaults.set(data, forKey: key)
        }
    }

    private static func loadHotkey(key: String) -> HotkeySpec? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(HotkeySpec.self, from: data)
    }
}

/// コピー履歴
final class HistoryStore: ObservableObject {
    static let shared = HistoryStore()
    private let fileName = "history.json"
    private let saveQueue = DispatchQueue(label: "KaiClip.history.save", qos: .utility)
    private var saveWorkItem: DispatchWorkItem?

    @Published private(set) var items: [HistoryItem] = []

    private init() {
        items = Storage.load([HistoryItem].self, from: fileName) ?? []
    }

    func add(_ item: HistoryItem) {
        items.removeAll { $0.plain == item.plain }
        items.insert(item, at: 0)
        trim()
    }

    /// 使った項目を先頭へ
    func moveToTop(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        var item = items.remove(at: index)
        item.date = Date()
        items.insert(item, at: 0)
        scheduleSave()
    }

    func trim() {
        let limit = max(1, AppSettings.shared.historyLimit)
        if items.count > limit {
            items = Array(items.prefix(limit))
        }
        scheduleSave()
    }

    func clear() {
        items = []
        scheduleSave()
    }

    /// 保存はまとめて裏で行う（コピーのたびに画面が固まらないように）
    private func scheduleSave() {
        saveWorkItem?.cancel()
        let snapshot = items
        let fileName = self.fileName
        let work = DispatchWorkItem {
            Storage.save(snapshot, to: fileName)
        }
        saveWorkItem = work
        saveQueue.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    /// 終了するときは待たずにすぐ保存
    func saveNow() {
        saveWorkItem?.cancel()
        Storage.save(items, to: fileName)
    }
}

/// スニペット（定型文）
final class SnippetStore: ObservableObject {
    static let shared = SnippetStore()
    private let fileName = "snippets.json"

    @Published var folders: [SnippetFolder] {
        didSet { Storage.save(folders, to: fileName) }
    }

    private init() {
        folders = Storage.load([SnippetFolder].self, from: fileName) ?? [
            SnippetFolder(name: "よく使う定型文", snippets: [
                Snippet(title: "あいさつ", content: "お世話になっております。")
            ])
        ]
    }

    func folder(id: UUID?) -> SnippetFolder? {
        guard let id else { return nil }
        return folders.first { $0.id == id }
    }

    func snippet(folderID: UUID?, snippetID: UUID?) -> Snippet? {
        guard let snippetID else { return nil }
        return folder(id: folderID)?.snippets.first { $0.id == snippetID }
    }

    func updateFolderName(id: UUID, name: String) {
        guard let i = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[i].name = name
    }

    func updateSnippet(folderID: UUID, snippet: Snippet) {
        guard let fi = folders.firstIndex(where: { $0.id == folderID }),
              let si = folders[fi].snippets.firstIndex(where: { $0.id == snippet.id }) else { return }
        folders[fi].snippets[si] = snippet
    }

    @discardableResult
    func addFolder() -> UUID {
        let folder = SnippetFolder(name: "新しいフォルダ")
        folders.append(folder)
        return folder.id
    }

    func deleteFolder(id: UUID) {
        folders.removeAll { $0.id == id }
    }

    @discardableResult
    func addSnippet(folderID: UUID) -> UUID? {
        guard let fi = folders.firstIndex(where: { $0.id == folderID }) else { return nil }
        let snippet = Snippet(title: "新しいスニペット", content: "")
        folders[fi].snippets.append(snippet)
        return snippet.id
    }

    func deleteSnippet(folderID: UUID, snippetID: UUID) {
        guard let fi = folders.firstIndex(where: { $0.id == folderID }) else { return }
        folders[fi].snippets.removeAll { $0.id == snippetID }
    }

    func moveFolders(from source: IndexSet, to destination: Int) {
        folders.move(fromOffsets: source, toOffset: destination)
    }

    func moveSnippets(folderID: UUID, from source: IndexSet, to destination: Int) {
        guard let fi = folders.firstIndex(where: { $0.id == folderID }) else { return }
        folders[fi].snippets.move(fromOffsets: source, toOffset: destination)
    }
}
