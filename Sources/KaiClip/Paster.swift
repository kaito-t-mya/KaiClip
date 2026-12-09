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
            // 許可がないと自動ペーストできない。クリップボードには入っているので⌘Vで貼れる
            NSSound.beep()
            return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            sendCommandV()
        }
    }

    private static func sendCommandV() {
        let source = CGEventSource(stateID: .combinedSessionState)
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

    static func openSettings() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
