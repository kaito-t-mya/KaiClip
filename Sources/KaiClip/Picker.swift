import AppKit
import SwiftUI

enum PickerMode {
    case history
    case snippets
}

struct PickerRow: Identifiable {
    let id: UUID
    let title: String
    let subtitle: String?
    let searchText: String
    /// formatted: ⌥を押していたら true
    let action: (Bool) -> Void
}

final class PickerModel: ObservableObject {
    @Published var mode: PickerMode = .history
    @Published var rows: [PickerRow] = []
    @Published var query = "" {
        didSet { selection = 0 }
    }
    @Published var selection = 0
    /// 表示するたびに増やして、検索欄にフォーカスを戻す
    @Published var focusToken = 0

    var onActivate: ((PickerRow, Bool) -> Void)?

    var filtered: [PickerRow] {
        let q = query.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return rows }
        return rows.filter { row in
            row.searchText.localizedCaseInsensitiveContains(q)
                || (row.subtitle?.localizedCaseInsensitiveContains(q) ?? false)
        }
    }

    func move(_ delta: Int) {
        let count = filtered.count
        guard count > 0 else { return }
        selection = min(max(selection + delta, 0), count - 1)
    }

    func activateSelected(formatted: Bool) {
        let list = filtered
        guard list.indices.contains(selection) else { return }
        onActivate?(list[selection], formatted)
    }

    func activate(index: Int, formatted: Bool) {
        let list = filtered
        guard list.indices.contains(index) else { return }
        onActivate?(list[index], formatted)
    }
}

struct PickerView: View {
    @ObservedObject var model: PickerModel
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: model.mode == .history ? "clock.arrow.circlepath" : "text.quote")
                    .foregroundStyle(.secondary)
                TextField(model.mode == .history ? "履歴を検索" : "スニペットを検索", text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($searchFocused)
            }
            .padding(10)

            Divider()

            let rows = model.filtered
            if rows.isEmpty {
                Text(emptyMessage)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                PickerRowView(row: row, number: index + 1, selected: index == model.selection)
                                    .id(index)
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        model.activate(index: index, formatted: NSEvent.modifierFlags.contains(.option))
                                    }
                                    .onHover { inside in
                                        if inside { model.selection = index }
                                    }
                            }
                        }
                        .padding(6)
                    }
                    .onChange(of: model.selection) { newValue in
                        proxy.scrollTo(newValue)
                    }
                }
            }

            Divider()

            Text(footer)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
        }
        .frame(width: 460, height: 420)
        .onAppear { searchFocused = true }
        .onChange(of: model.focusToken) { _ in
            DispatchQueue.main.async { searchFocused = true }
        }
    }

    private var emptyMessage: String {
        switch model.mode {
        case .history:
            return model.query.isEmpty ? "まだ履歴がありません" : "見つかりませんでした"
        case .snippets:
            return model.query.isEmpty
                ? "スニペットがありません\nメニューバーのKaiClip →「スニペットを編集…」から追加できます"
                : "見つかりませんでした"
        }
    }

    private var footer: String {
        switch model.mode {
        case .history:
            return "↩ 書式なしで貼る　⌥↩ 書式つきで貼る　esc 閉じる"
        case .snippets:
            return "↩ 貼る　esc 閉じる"
        }
    }
}

struct PickerRowView: View {
    let row: PickerRow
    let number: Int
    let selected: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(number)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 22, alignment: .trailing)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let subtitle = row.subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(selected ? Color.accentColor.opacity(0.25) : Color.clear)
        )
    }
}

/// キー入力を受け取れるパネル（他のアプリをアクティブにしたまま表示する）
final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class PickerController: NSObject, NSWindowDelegate {
    static let shared = PickerController()

    let model = PickerModel()
    private let panel: KeyPanel
    private var keyMonitor: Any?

    override init() {
        panel = KeyPanel(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 420),
            styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        super.init()
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.standardWindowButton(.closeButton)?.isHidden = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.delegate = self
        panel.contentView = NSHostingView(rootView: PickerView(model: model))

        model.onActivate = { [weak self] row, formatted in
            self?.close()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                row.action(formatted)
            }
        }
    }

    func show(mode: PickerMode) {
        if panel.isVisible {
            let sameMode = model.mode == mode
            close()
            if sameMode { return }
        }
        model.mode = mode
        model.rows = mode == .history ? historyRows() : snippetRows()
        model.query = ""
        model.selection = 0

        positionNearMouse()
        panel.makeKeyAndOrderFront(nil)
        model.focusToken += 1
        installKeyMonitor()
    }

    func close() {
        removeKeyMonitor()
        panel.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        close()
    }

    private func positionNearMouse() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        let size = panel.frame.size
        var origin = NSPoint(x: mouse.x - 20, y: mouse.y - size.height + 10)
        if let visible = screen?.visibleFrame {
            origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
            origin.y = min(max(origin.y, visible.minY + 8), visible.maxY - size.height - 8)
        }
        panel.setFrameOrigin(origin)
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel.isKeyWindow else { return event }
            switch Int(event.keyCode) {
            case 125: // ↓
                self.model.move(1)
                return nil
            case 126: // ↑
                self.model.move(-1)
                return nil
            case 36, 76: // Return / Enter
                self.model.activateSelected(formatted: event.modifierFlags.contains(.option))
                return nil
            case 53: // esc
                self.close()
                return nil
            default:
                return event
            }
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        keyMonitor = nil
    }

    private func historyRows() -> [PickerRow] {
        HistoryStore.shared.items.map { item in
            PickerRow(
                id: item.id,
                title: oneLine(item.plain),
                subtitle: nil,
                searchText: item.plain
            ) { formatted in
                Paster.paste(text: item.plain, rtf: item.rtf, html: item.html, formatted: formatted)
                HistoryStore.shared.moveToTop(id: item.id)
            }
        }
    }

    private func snippetRows() -> [PickerRow] {
        SnippetStore.shared.folders.flatMap { folder in
            folder.snippets.map { snippet in
                PickerRow(
                    id: snippet.id,
                    title: snippet.title.isEmpty ? oneLine(snippet.content) : snippet.title,
                    subtitle: folder.name,
                    searchText: snippet.title + "\n" + snippet.content
                ) { _ in
                    Paster.paste(text: snippet.content, formatted: false)
                }
            }
        }
    }

    private func oneLine(_ text: String) -> String {
        let collapsed = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return String(collapsed.prefix(120))
    }
}
