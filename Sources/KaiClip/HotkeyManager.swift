import AppKit
import Carbon

/// グローバルショートカットの登録
final class HotkeyManager {
    static let shared = HotkeyManager()

    var onHistory: (() -> Void)?
    var onSnippet: (() -> Void)?

    /// 登録に失敗したショートカット（他のアプリとかぶっているなど）
    private(set) var failures: [String] = []

    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var handlerInstalled = false
    private let signature: OSType = 0x4B41_4943 // "KAIC"

    func reloadAll() {
        installHandlerIfNeeded()
        unregisterAll()
        failures = []
        register(id: 1, spec: AppSettings.shared.historyHotkey, name: "履歴")
        register(id: 2, spec: AppSettings.shared.snippetHotkey, name: "スニペット")
    }

    /// ショートカットを記録している間は一時停止
    func pause() {
        unregisterAll()
    }

    private func unregisterAll() {
        for (_, ref) in refs {
            UnregisterEventHotKey(ref)
        }
        refs.removeAll()
    }

    private func register(id: UInt32, spec: HotkeySpec, name: String) {
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: signature, id: id)
        let status = RegisterEventHotKey(spec.keyCode, spec.modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        if status == noErr, let ref {
            refs[id] = ref
        } else {
            failures.append("\(name)（\(spec.display)）")
        }
    }

    private func installHandlerIfNeeded() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hotKeyID = EventHotKeyID()
            GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            let id = hotKeyID.id
            DispatchQueue.main.async {
                HotkeyManager.shared.fire(id: id)
            }
            return noErr
        }, 1, &eventType, nil, nil)
    }

    fileprivate func fire(id: UInt32) {
        switch id {
        case 1: onHistory?()
        case 2: onSnippet?()
        default: break
        }
    }
}

/// キー入力からショートカットの表示文字列などを作る
enum HotkeyFormatter {
    static func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var result = 0
        if flags.contains(.command) { result |= cmdKey }
        if flags.contains(.shift) { result |= shiftKey }
        if flags.contains(.option) { result |= optionKey }
        if flags.contains(.control) { result |= controlKey }
        return UInt32(result)
    }

    static func symbols(_ flags: NSEvent.ModifierFlags) -> String {
        var s = ""
        if flags.contains(.control) { s += "⌃" }
        if flags.contains(.option) { s += "⌥" }
        if flags.contains(.shift) { s += "⇧" }
        if flags.contains(.command) { s += "⌘" }
        return s
    }

    static func keyName(_ event: NSEvent) -> String {
        switch Int(event.keyCode) {
        case kVK_Space: return "Space"
        case kVK_Return: return "↩"
        case kVK_Tab: return "⇥"
        case kVK_Delete: return "⌫"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        default:
            return (event.charactersIgnoringModifiers ?? "?").uppercased()
        }
    }
}
