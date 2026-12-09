import AppKit
import SwiftUI

/// スニペットの編集画面（フォルダ｜スニペット｜内容 の3列）
struct SnippetEditorView: View {
    @ObservedObject private var store = SnippetStore.shared
    @State private var folderID: UUID?
    @State private var snippetID: UUID?

    var body: some View {
        HSplitView {
            folderColumn
                .frame(minWidth: 170, idealWidth: 190, maxWidth: 260)
            snippetColumn
                .frame(minWidth: 190, idealWidth: 220, maxWidth: 320)
            detailColumn
                .frame(minWidth: 320, maxWidth: .infinity)
        }
        .frame(minWidth: 760, minHeight: 440)
        .onAppear {
            if folderID == nil { folderID = store.folders.first?.id }
        }
        .onChange(of: folderID) { _ in
            snippetID = store.folder(id: folderID)?.snippets.first?.id
        }
    }

    // MARK: フォルダ

    private var folderColumn: some View {
        VStack(spacing: 0) {
            List(selection: $folderID) {
                Section("フォルダ") {
                    ForEach(store.folders) { folder in
                        Label(folder.name.isEmpty ? "（名前なし）" : folder.name, systemImage: "folder")
                            .tag(folder.id)
                    }
                    .onMove { store.moveFolders(from: $0, to: $1) }
                }
            }
            Divider()
            HStack {
                Button {
                    folderID = store.addFolder()
                } label: { Image(systemName: "plus") }
                .help("フォルダを追加")
                Button {
                    if let folderID { confirmDeleteFolder(folderID) }
                } label: { Image(systemName: "minus") }
                .disabled(folderID == nil)
                .help("フォルダを削除")
                Spacer()
            }
            .buttonStyle(.borderless)
            .padding(6)
        }
    }

    // MARK: スニペット一覧

    private var snippetColumn: some View {
        VStack(spacing: 0) {
            if let folder = store.folder(id: folderID) {
                TextField("フォルダ名", text: folderNameBinding(folder.id))
                    .textFieldStyle(.roundedBorder)
                    .padding(8)
                List(selection: $snippetID) {
                    ForEach(folder.snippets) { snippet in
                        Text(snippet.title.isEmpty ? "（無題）" : snippet.title)
                            .lineLimit(1)
                            .tag(snippet.id)
                    }
                    .onMove { store.moveSnippets(folderID: folder.id, from: $0, to: $1) }
                }
                Divider()
                HStack {
                    Button {
                        snippetID = store.addSnippet(folderID: folder.id)
                    } label: { Image(systemName: "plus") }
                    .help("スニペットを追加")
                    Button {
                        if let snippetID {
                            store.deleteSnippet(folderID: folder.id, snippetID: snippetID)
                            self.snippetID = nil
                        }
                    } label: { Image(systemName: "minus") }
                    .disabled(snippetID == nil)
                    .help("スニペットを削除")
                    Spacer()
                }
                .buttonStyle(.borderless)
                .padding(6)
            } else {
                placeholder("左でフォルダを選んでください")
            }
        }
    }

    // MARK: 内容

    private var detailColumn: some View {
        Group {
            if let folderID, let snippet = store.snippet(folderID: folderID, snippetID: snippetID) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("タイトル").font(.caption).foregroundStyle(.secondary)
                    TextField("タイトル", text: snippetBinding(folderID, snippet.id, \.title))
                        .textFieldStyle(.roundedBorder)
                    Text("内容（この文章が貼り付けられます）").font(.caption).foregroundStyle(.secondary)
                    TextEditor(text: snippetBinding(folderID, snippet.id, \.content))
                        .font(.body)
                        .border(Color.secondary.opacity(0.3))
                }
                .padding(12)
            } else {
                placeholder("スニペットを選ぶか、＋で追加してください")
            }
        }
    }

    // MARK: ヘルパー

    private func placeholder(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func folderNameBinding(_ id: UUID) -> Binding<String> {
        Binding(
            get: { store.folder(id: id)?.name ?? "" },
            set: { store.updateFolderName(id: id, name: $0) }
        )
    }

    private func snippetBinding(_ folderID: UUID, _ snippetID: UUID, _ keyPath: WritableKeyPath<Snippet, String>) -> Binding<String> {
        Binding(
            get: { store.snippet(folderID: folderID, snippetID: snippetID)?[keyPath: keyPath] ?? "" },
            set: { newValue in
                guard var snippet = store.snippet(folderID: folderID, snippetID: snippetID) else { return }
                snippet[keyPath: keyPath] = newValue
                store.updateSnippet(folderID: folderID, snippet: snippet)
            }
        )
    }

    private func confirmDeleteFolder(_ id: UUID) {
        let count = store.folder(id: id)?.snippets.count ?? 0
        let alert = NSAlert()
        alert.messageText = "このフォルダを削除しますか？"
        alert.informativeText = "中のスニペット\(count)件も一緒に削除されます。元に戻せません。"
        alert.addButton(withTitle: "削除")
        alert.addButton(withTitle: "キャンセル")
        if alert.runModal() == .alertFirstButtonReturn {
            store.deleteFolder(id: id)
            folderID = store.folders.first?.id
        }
    }
}
