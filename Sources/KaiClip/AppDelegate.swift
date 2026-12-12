import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 一時的な場所やダウンロードフォルダから起動していたら、正しい場所から起動し直す
        if AppLocation.fixOnLaunch() {
            return
        }

        _ = AppSettings.shared
        _ = HistoryStore.shared
        _ = SnippetStore.shared

        setupMainMenu()
        setupStatusItem()
        ClipboardMonitor.shared.start()

        HotkeyManager.shared.onHistory = { PickerController.shared.show(mode: .history) }
        HotkeyManager.shared.onSnippet = { PickerController.shared.show(mode: .snippets) }
        HotkeyManager.shared.reloadAll()

        if !HotkeyManager.shared.failures.isEmpty {
            showHotkeyConflictAlert()
        }
        Accessibility.checkOnLaunch()
        Updater.shared.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        HistoryStore.shared.saveNow()
    }

    // MARK: 編集メニュー（⌘C・⌘V・⌘X・⌘A・⌘Zを効かせるため）

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "KaiClip")
        appMenu.addItem(withTitle: "KaiClipを終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "編集")
        editMenu.addItem(withTitle: "取り消す", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "やり直す", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "カット", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "コピー", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "ペースト", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "すべてを選択", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "ウインドウ")
        windowMenu.addItem(withTitle: "閉じる", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)

        NSApp.mainMenu = mainMenu
    }

    // MARK: メニューバー

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            // 専用アイコン（パゴダのクリップ＋顔＋パダウ）。見つからなければMac標準のアイコン
            let image = Bundle.main.image(forResource: "MenuBarIcon")
                ?? NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: "KaiClip")
            image?.size = NSSize(width: 18, height: 18)
            image?.isTemplate = true
            image?.accessibilityDescription = "KaiClip"
            button.image = image
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    @objc private func openHistory() {
        PickerController.shared.show(mode: .history)
    }

    @objc private func openSnippets() {
        PickerController.shared.show(mode: .snippets)
    }

    @objc private func openSnippetEditor() {
        AppActions.openWindow(id: "snippets", title: "スニペットを編集", view: SnippetEditorView())
    }

    @objc private func openSettings() {
        AppActions.openWindow(id: "settings", title: "KaiClipの設定", view: SettingsView())
    }

    @objc private func showUnreadable() {
        guard let unreadable = ClipboardMonitor.shared.lastUnreadable else { return }
        let alert = NSAlert()
        alert.messageText = "文字として読み取れないコピーがありました"
        alert.informativeText = """
        コピーした内容に、KaiClipが文字として読める形式がありませんでした。
        この画面のスクショを開発者に送ってもらえると、読めるように直せます（コピーした中身は記録していません）。

        形式：
        \(unreadable.types.joined(separator: "\n"))
        """
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "この表示を消す")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertSecondButtonReturn {
            ClipboardMonitor.shared.clearUnreadable()
        }
    }

    @objc private func showUpdate() {
        Updater.shared.promptAvailable()
    }

    @objc private func checkUpdates() {
        Updater.shared.check(userInitiated: true)
    }

    @objc private func clearHistory() {
        AppActions.confirmClearHistory()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func showHotkeyConflictAlert() {
        let alert = NSAlert()
        alert.messageText = "ショートカットを登録できませんでした"
        alert.informativeText = """
        \(HotkeyManager.shared.failures.joined(separator: "、")) は、他のアプリが使っている可能性があります。

        Clipyを使っている場合は、Clipyを終了してからKaiClipを起動し直してください。
        または、メニューバーのKaiClip →「設定…」→「ショートカット」で別のキーに変えられます。
        """
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}

extension AppDelegate: NSMenuDelegate {
    /// 開くたびにショートカット表示を最新にする
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let settings = AppSettings.shared

        // 記録できているかひと目でわかるように
        let history = HistoryStore.shared.items
        let status: String
        if let latest = history.first {
            let formatter = DateFormatter()
            formatter.dateFormat = "H:mm:ss"
            status = "履歴 \(history.count)件（最新 \(formatter.string(from: latest.date))）"
        } else {
            status = "履歴 0件"
        }
        if let update = Updater.shared.available {
            let kind = update.tag == "beta" ? "試作版" : "新しい版"
            menu.addItem(item("⬆️ \(kind)があります（\(update.info.version)）…", #selector(showUpdate)))
            menu.addItem(.separator())
        }

        if let unreadable = ClipboardMonitor.shared.lastUnreadable {
            let formatter = DateFormatter()
            formatter.dateFormat = "H:mm"
            menu.addItem(item("⚠️ 記録できなかったコピーがあります（\(formatter.string(from: unreadable.date))）…", #selector(showUnreadable)))
        }

        let infoItem = NSMenuItem(title: status, action: nil, keyEquivalent: "")
        infoItem.isEnabled = false
        menu.addItem(infoItem)
        menu.addItem(.separator())

        menu.addItem(item("履歴を開く（\(settings.historyHotkey.display)）", #selector(openHistory)))
        menu.addItem(item("スニペットを開く（\(settings.snippetHotkey.display)）", #selector(openSnippets)))
        menu.addItem(.separator())
        menu.addItem(item("スニペットを編集…", #selector(openSnippetEditor)))
        menu.addItem(item("設定…", #selector(openSettings)))
        menu.addItem(item("アップデートを確認…", #selector(checkUpdates)))
        menu.addItem(.separator())
        menu.addItem(item("履歴をすべて消去…", #selector(clearHistory)))
        menu.addItem(.separator())
        menu.addItem(item("KaiClipを終了", #selector(quit)))
        menu.addItem(.separator())
        let versionItem = NSMenuItem(title: "KaiClip \(AppActions.versionString)", action: nil, keyEquivalent: "")
        versionItem.isEnabled = false
        menu.addItem(versionItem)
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }
}

/// どこからでも呼ぶ操作
enum AppActions {
    private static var windows: [String: NSWindow] = [:]

    static var versionString: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "開発版"
    }

    static func openWindow<V: View>(id: String, title: String, view: V) {
        NSApp.activate(ignoringOtherApps: true)
        if let window = windows[id] {
            window.makeKeyAndOrderFront(nil)
            return
        }
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = title
        window.styleMask.insert([.resizable, .closable, .titled, .miniaturizable])
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        windows[id] = window
    }

    static func confirmClearHistory() {
        let alert = NSAlert()
        alert.messageText = "履歴をすべて消去しますか？"
        alert.informativeText = "保存されている履歴\(HistoryStore.shared.items.count)件がすべて消えます。元に戻せません。スニペットは消えません。"
        alert.addButton(withTitle: "消去")
        alert.addButton(withTitle: "キャンセル")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            HistoryStore.shared.clear()
        }
    }
}
