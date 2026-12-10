import AppKit
import SwiftUI
import ServiceManagement
import UniformTypeIdentifiers

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsView()
                .tabItem { Label("一般", systemImage: "gearshape") }
            ShortcutSettingsView()
                .tabItem { Label("ショートカット", systemImage: "keyboard") }
            ExcludedAppsView()
                .tabItem { Label("除外アプリ", systemImage: "nosign") }
        }
        .padding()
        .frame(width: 520, height: 400)
    }
}

// MARK: - 一般

struct GeneralSettingsView: View {
    @ObservedObject private var settings = AppSettings.shared
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var launchError: String?
    @State private var trusted = Accessibility.isTrusted

    var body: some View {
        Form {
            Stepper(value: $settings.historyLimit, in: 10...500, step: 10) {
                Text("保存する履歴の数：\(settings.historyLimit)件")
            }

            Toggle("ログイン時に起動", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { newValue in
                    setLaunchAtLogin(newValue)
                }
            if let launchError {
                Text(launchError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            Toggle("新しい版を自動で確認する", isOn: $settings.autoCheckUpdates)
            Toggle("試作版も受け取る（テストする人向け）", isOn: $settings.receiveBeta)
            HStack {
                Button("今すぐアップデートを確認") { Updater.shared.check(userInitiated: true) }
                Spacer()
            }

            HStack {
                Text(trusted ? "✅ アクセシビリティ：許可済み" : "⚠️ アクセシビリティ：未許可（自動で貼り付けできません）")
                Spacer()
                if !trusted {
                    Button("システム設定を開く") { Accessibility.openSettings() }
                }
            }

            HStack {
                Button("履歴をすべて消去…") { AppActions.confirmClearHistory() }
                Spacer()
                Text("バージョン \(AppActions.versionString)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .onAppear { trusted = Accessibility.isTrusted }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchError = nil
        } catch {
            launchError = "設定できませんでした：\(error.localizedDescription)\nKaiClipを「アプリケーション」フォルダに入れてから試してください。"
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

// MARK: - ショートカット

struct ShortcutSettingsView: View {
    @ObservedObject private var settings = AppSettings.shared
    @State private var failures = HotkeyManager.shared.failures

    var body: some View {
        Form {
            LabeledContent("履歴を開く") {
                HotkeyRecorder(spec: $settings.historyHotkey) { refresh() }
            }
            LabeledContent("スニペットを開く") {
                HotkeyRecorder(spec: $settings.snippetHotkey) { refresh() }
            }
            Button("初期設定に戻す") {
                settings.historyHotkey = .defaultHistory
                settings.snippetHotkey = .defaultSnippet
                refresh()
            }
            Text("ボタンを押してから、使いたいキーの組み合わせを押してください（⌘・⌃・⌥のどれかを含める）。")
                .font(.caption)
                .foregroundStyle(.secondary)
            if !failures.isEmpty {
                Text("⚠️ 登録できませんでした：\(failures.joined(separator: "、"))\nClipyなど、他のアプリが同じキーを使っている可能性があります。")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .onAppear { refresh() }
    }

    private func refresh() {
        failures = HotkeyManager.shared.failures
    }
}

struct HotkeyRecorder: View {
    @Binding var spec: HotkeySpec
    var onChange: () -> Void = {}
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        Button(recording ? "キーを押してください（escで取消）" : spec.display) {
            if recording {
                stop()
            } else {
                start()
            }
        }
        .frame(minWidth: 220)
    }

    private func start() {
        recording = true
        HotkeyManager.shared.pause()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // esc
                stop()
                return nil
            }
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            if flags.intersection([.command, .option, .control]).isEmpty {
                NSSound.beep()
                return nil
            }
            spec = HotkeySpec(
                keyCode: UInt32(event.keyCode),
                modifiers: HotkeyFormatter.carbonModifiers(flags),
                display: HotkeyFormatter.symbols(flags) + HotkeyFormatter.keyName(event)
            )
            stop()
            return nil
        }
    }

    private func stop() {
        recording = false
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
        HotkeyManager.shared.reloadAll()
        onChange()
    }
}

// MARK: - 除外アプリ

struct ExcludedAppsView: View {
    @ObservedObject private var settings = AppSettings.shared
    @State private var selection: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("ここに入れたアプリでコピーした内容は、履歴に保存しません。")
                .font(.caption)
                .foregroundStyle(.secondary)
            List(selection: $selection) {
                ForEach(settings.excludedBundleIDs, id: \.self) { bundleID in
                    Text(appName(for: bundleID)).tag(bundleID)
                }
            }
            .overlay {
                if settings.excludedBundleIDs.isEmpty {
                    Text("除外アプリはありません")
                        .foregroundStyle(.secondary)
                }
            }
            HStack {
                Button { addApp() } label: { Image(systemName: "plus") }
                Button {
                    if let selection {
                        settings.excludedBundleIDs.removeAll { $0 == selection }
                    }
                    selection = nil
                } label: { Image(systemName: "minus") }
                .disabled(selection == nil)
                Spacer()
            }
            .buttonStyle(.borderless)
        }
    }

    private func appName(for bundleID: String) -> String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return FileManager.default.displayName(atPath: url.path)
        }
        return bundleID
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "除外に追加"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if let id = Bundle(url: url)?.bundleIdentifier, !settings.excludedBundleIDs.contains(id) {
                settings.excludedBundleIDs.append(id)
            }
        }
    }
}
