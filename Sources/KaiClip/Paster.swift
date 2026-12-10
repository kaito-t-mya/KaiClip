import AppKit

/// クリップボードに入れて ⌘V を送る
enum Paster {
    static func paste(text: String, rtf: Data? = nil, html: Data? = nil, formatted: Bool) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        if formatted {
            if let rtf { pasteboard.setData(rtf, forType: .rtf) }
            if let html { pasteboard.setData(html, forType: .html) }
        }
        ClipboardMonitor.shared.markOwnWrite()

        guard Accessibility.isTrusted else {
            // 許可がないと自動ペーストできない。黙って失敗しないように、はっきり知らせる
            Accessibility.showPasteBlockedAlert()
            return
        }

        // ⇧や⌥を押したままだと「⇧⌘V」などになって、KaiClip自身の呼び出しキーとぶつかる。
        // 指が離れるのを少し待ってから、KaiClipのショートカットを止めた状態で ⌘V を送る。
        waitForModifierRelease(deadline: Date().addingTimeInterval(0.6)) {
            HotkeyManager.shared.pause()
            sendCommandV()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                HotkeyManager.shared.reloadAll()
            }
        }
    }

    private static func waitForModifierRelease(deadline: Date, then action: @escaping () -> Void) {
        let held = CGEventSource.flagsState(.combinedSessionState)
            .intersection([.maskShift, .maskAlternate, .maskControl, .maskCommand])
        if held.isEmpty || Date() >= deadline {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: action)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
            waitForModifierRelease(deadline: deadline, then: action)
        }
    }

    private static func sendCommandV() {
        // privateState：実際に押しているキーの状態を混ぜず、⌘Vだけを送る
        let source = CGEventSource(stateID: .privateState)
        let vKey: CGKeyCode = 9
        let down = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: true)
        down?.flags = .maskCommand
        let up = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: false)
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }
}

enum Accessibility {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func checkOnLaunch() {
        guard !isTrusted else { return }
        let alert = NSAlert()
        alert.messageText = "アクセシビリティの許可が必要です"
        alert.informativeText = """
        KaiClipが選んだ項目を自動で貼り付けるには、Macの「アクセシビリティ」でKaiClipを許可する必要があります。

        「システム設定を開く」を押して、一覧のKaiClipをオンにしてください。オンにしたあと、KaiClipを一度終了して起動し直してください。
        """
        alert.addButton(withTitle: "システム設定を開く")
        alert.addButton(withTitle: "あとで")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            openSettings()
        }
    }

    private static var lastBlockedAlert = Date.distantPast

    /// 自動ペーストできなかったときのお知らせ
    static func showPasteBlockedAlert() {
        NSSound.beep()
        // 連続で出さない
        guard Date().timeIntervalSince(lastBlockedAlert) > 10 else { return }
        lastBlockedAlert = Date()

        let alert = NSAlert()
        alert.messageText = "自動で貼り付けできませんでした"
        alert.informativeText = """
        選んだ内容はクリップボードに入っているので、貼りたい場所で ⌘V を押せば貼れます。

        自動で貼るには、アクセシビリティの許可が必要です。
        システム設定 → プライバシーとセキュリティ → アクセシビリティ で、KaiClipを「−」で削除 →「＋」で追加してオン → KaiClipを再起動してください。
        """
        alert.addButton(withTitle: "システム設定を開く")
        alert.addButton(withTitle: "閉じる")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            openSettings()
        }
    }

    static func openSettings() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
