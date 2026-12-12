import AppKit
import SwiftUI

enum PickerLayout {
    static let width: CGFloat = 340
    static let height: CGFloat = 324
}

enum PickerMode {
    case history
    case snippets
}

struct PickerRow: Identifiable {
    enum Kind {
        case item
        case folder
    }

    let id: UUID
    var kind: Kind = .item
    let title: String
    let subtitle: String?
    /// 右側に出す小さい文字（フォルダの件数など）
    var trailing: String? = nil
    let searchText: String
    /// スニペットが入っているフォルダ
    var folderID: UUID? = nil
    /// formatted: ⌥を押していたら true
    let action: (Bool) -> Void
}

final class PickerModel: ObservableObject {
    @Published var mode: PickerMode = .history
    /// スニペットで開いているフォルダ（nil ならフォルダの一覧）
    @Published var folderID: UUID?
    @Published var query = "" {
        didSet {
            selection = 0
            scrollToken += 1
        }
    }
    @Published var selection = 0
    /// キーボードで選択を動かしたときだけ増やす（マウスでスクロール中は自動で戻さない）
    @Published var scrollToken = 0
    /// 表示するたびに増やして、検索欄にフォーカスを戻す
    @Published var focusToken = 0
    /// 一覧の中身が丸ごと変わったときに増やして、一覧を作り直す
    @Published var listToken = 0

    // 開いたときに作っておく一覧
    var historyRows: [PickerRow] = []
    var folderRows: [PickerRow] = []
    var snippetRows: [PickerRow] = []

    var onActivate: ((PickerRow, Bool) -> Void)?

    var currentFolderName: String? {
        guard let folderID else { return nil }
        return folderRows.first { $0.id == folderID }?.title
    }

    /// 今表示する一覧（検索の絞り込みも含む）
    var filtered: [PickerRow] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let base: [PickerRow]
        switch mode {
        case .history:
            base = historyRows
        case .snippets:
            if let folderID {
                base = snippetRows.filter { $0.folderID == folderID }
            } else if q.isEmpty {
                base = folderRows
            } else {
                // フォルダの一覧で文字を打ったら、全部のスニペットから探す
                base = snippetRows
            }
        }
        if q.isEmpty { return base }
        return base.filter { row in
            row.searchText.localizedCaseInsensitiveContains(q)
                || (row.subtitle?.localizedCaseInsensitiveContains(q) ?? false)
        }
    }

    func load(history: [PickerRow], folders: [PickerRow], snippets: [PickerRow]) {
        historyRows = history
        folderRows = folders
        snippetRows = snippets
        listToken += 1
    }

    /// パネルを開いたまま、履歴とスニペットを切り替える
    func switchMode(_ newMode: PickerMode) {
        guard newMode != mode else { return }
        mode = newMode
        folderID = nil
        resetList()
    }

    func toggleMode() {
        switchMode(mode == .history ? .snippets : .history)
    }

    func openFolder(_ id: UUID) {
        mode = .snippets
        folderID = id
        resetList()
    }

    /// 1つ上に戻る（フォルダの中 → フォルダ一覧 → 履歴）
    func goBack() {
        guard mode == .snippets else { return }
        if let current = folderID {
            folderID = nil
            resetList()
            if let index = folderRows.firstIndex(where: { $0.id == current }) {
                selection = index
                scrollToken += 1
            }
        } else {
            switchMode(.history)
        }
    }

    /// 選んでいる行がフォルダなら開く。開いたら true
    @discardableResult
    func openSelectedFolder() -> Bool {
        let list = filtered
        guard list.indices.contains(selection), list[selection].kind == .folder else { return false }
        openFolder(list[selection].id)
        return true
    }

    private func resetList() {
        query = ""
        selection = 0
        listToken += 1
        focusToken += 1
    }

    func move(_ delta: Int) {
        let count = filtered.count
        guard count > 0 else { return }
        selection = min(max(selection + delta, 0), count - 1)
        scrollToken += 1
    }

    func activateSelected(formatted: Bool) {
        activate(index: selection, formatted: formatted)
    }

    func activate(index: Int, formatted: Bool) {
        let list = filtered
        guard list.indices.contains(index) else { return }
        let row = list[index]
        if row.kind == .folder {
            openFolder(row.id)
        } else {
            onActivate?(row, formatted)
        }
    }
}

struct PickerView: View {
    @ObservedObject var model: PickerModel
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ModeButton(title: "履歴", systemImage: "clock.arrow.circlepath", selected: model.mode == .history) {
                    model.switchMode(.history)
                }
                ModeButton(title: "スニペット", systemImage: "text.quote", selected: model.mode == .snippets) {
                    if model.mode == .snippets {
                        model.folderID = nil
                        model.query = ""
                        model.listToken += 1
                    } else {
                        model.switchMode(.snippets)
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 6)
            .padding(.top, 6)

            if let folderName = model.currentFolderName {
                Button {
                    model.goBack()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "chevron.left")
                        Image(systemName: "folder")
                        Text(folderName).lineLimit(1)
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.top, 5)
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField(searchPlaceholder, text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused($searchFocused)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)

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
                        LazyVStack(spacing: 1) {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                PickerRowView(row: row, number: index + 1, selected: index == model.selection)
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        model.activate(index: index, formatted: NSEvent.modifierFlags.contains(.option))
                                    }
                                    .onHover { inside in
                                        if inside { model.selection = index }
                                    }
                            }
                        }
                        .padding(4)
                    }
                    .onChange(of: model.scrollToken) { _ in
                        let list = model.filtered
                        if list.indices.contains(model.selection) {
                            proxy.scrollTo(list[model.selection].id)
                        }
                    }
                }
                // 履歴⇔スニペット、フォルダの出入りのたびに一覧を作り直す（前の表示が残らないように）
                .id(model.listToken)
            }

            Divider()

            Text(footer)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
        }
        .frame(width: PickerLayout.width, height: PickerLayout.height)
        .onAppear { searchFocused = true }
        .onChange(of: model.focusToken) { _ in
            DispatchQueue.main.async { searchFocused = true }
        }
    }

    private var searchPlaceholder: String {
        switch model.mode {
        case .history:
            return "履歴を検索"
        case .snippets:
            if let name = model.currentFolderName {
                return "「\(name)」の中を検索"
            }
            return "スニペットを検索"
        }
    }

    private var emptyMessage: String {
        if !model.query.isEmpty { return "見つかりませんでした" }
        switch model.mode {
        case .history:
            return "まだ履歴がありません"
        case .snippets:
            if model.folderID != nil {
                return "このフォルダにはスニペットがありません"
            }
            return "スニペットがありません\nメニューバーのKaiClip →「スニペットを編集…」から追加できます"
        }
    }

    private var footer: String {
        switch model.mode {
        case .history:
            return "↩ 書式なし　⌥↩ 書式つき　→ スニペット　esc 閉じる"
        case .snippets:
            if model.folderID != nil {
                return "↩ 貼る　← 戻る　esc 閉じる"
            }
            if !model.query.isEmpty {
                return "↩ 貼る　esc 閉じる"
            }
            return "↩/→ 開く　← 履歴　esc 閉じる"
        }
    }
}

/// 「履歴」「スニペット」の切り替えボタン
struct ModeButton: View {
    let title: String
    let systemImage: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 11, weight: selected ? .semibold : .regular))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .foregroundStyle(selected ? Color.primary : Color.secondary)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(selected ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.05))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct PickerRowView: View {
    let row: PickerRow
    let number: Int
    let selected: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("\(number)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 18, alignment: .trailing)
            if row.kind == .folder {
                Image(systemName: "folder")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(row.title)
                    .font(.system(size: 12))
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let subtitle = row.subtitle {
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if let trailing = row.trailing {
                Text(trailing)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if row.kind == .folder {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 5)
        .background(
            RoundedRectangle(cornerRadius: 5)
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
            contentRect: NSRect(x: 0, y: 0, width: PickerLayout.width, height: PickerLayout.height),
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
            if model.mode == mode {
                close()
            } else {
                model.switchMode(mode)
            }
            return
        }
        // 直前のコピーが確実に入るように、開く前に一度確認する
        ClipboardMonitor.shared.checkNow()

        model.load(history: historyRows(), folders: folderRows(), snippets: snippetRows())
        model.mode = mode
        model.folderID = nil
        model.query = ""
        model.selection = 0

        positionPanel()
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

    /// 文字カーソルの右に出す（取れなければマウスの右下）
    private func positionPanel() {
        let size = panel.frame.size
        let gap: CGFloat = 6
        var origin: NSPoint
        let anchor: NSPoint

        if let caret = CaretLocator.caretRect() {
            anchor = NSPoint(x: caret.midX, y: caret.midY)
            // 上端をカーソルの上端にそろえて、右側に置く
            origin = NSPoint(x: caret.maxX + gap, y: caret.maxY - size.height)
            if let visible = screen(containing: anchor)?.visibleFrame,
               origin.x + size.width > visible.maxX - 8 {
                // 右に入りきらなければ左側に
                origin.x = caret.minX - size.width - gap
            }
        } else {
            let mouse = NSEvent.mouseLocation
            anchor = mouse
            origin = NSPoint(x: mouse.x + 12, y: mouse.y - size.height)
        }

        if let visible = screen(containing: anchor)?.visibleFrame {
            origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
            origin.y = min(max(origin.y, visible.minY + 8), visible.maxY - size.height - 8)
        }
        panel.setFrameOrigin(origin)
    }

    private func screen(containing point: NSPoint) -> NSScreen? {
        NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main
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
            case 124: // →：履歴 → スニペット、フォルダ → 中身
                // 検索欄に文字があるときは、普通にカーソルを動かす
                guard self.model.query.isEmpty else { return event }
                if self.model.mode == .history {
                    self.model.switchMode(.snippets)
                    return nil
                }
                return self.model.openSelectedFolder() ? nil : event
            case 123: // ←：中身 → フォルダ一覧 → 履歴
                guard self.model.query.isEmpty, self.model.mode == .snippets else { return event }
                self.model.goBack()
                return nil
            case 48: // tab：履歴とスニペットを切り替え
                self.model.toggleMode()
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

    private func folderRows() -> [PickerRow] {
        SnippetStore.shared.folders.map { folder in
            PickerRow(
                id: folder.id,
                kind: .folder,
                title: folder.name.isEmpty ? "（名前なし）" : folder.name,
                subtitle: nil,
                trailing: "\(folder.snippets.count)",
                searchText: folder.name
            ) { _ in }
        }
    }

    private func snippetRows() -> [PickerRow] {
        SnippetStore.shared.folders.flatMap { folder in
            folder.snippets.map { snippet in
                PickerRow(
                    id: snippet.id,
                    title: snippet.title.isEmpty ? oneLine(snippet.content) : snippet.title,
                    subtitle: oneLine(snippet.content),
                    searchText: folder.name + "\n" + snippet.title + "\n" + snippet.content,
                    folderID: folder.id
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
