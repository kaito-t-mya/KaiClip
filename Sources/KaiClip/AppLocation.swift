import AppKit

/// KaiClipが正しい場所（アプリケーションフォルダ）から起動しているかを整える
///
/// ネットからダウンロードしたアプリを開くと、macOSは安全のために一時的な場所
/// （App Translocation）にコピーして起動することがある。その場所からは自動アップデートで
/// 入れ替えられないので、起動時に本来の場所から起動し直す。
enum AppLocation {
    static let relaunchedFlag = "--kaiclip-relaunched"

    static var isTranslocated: Bool {
        Bundle.main.bundlePath.contains("/AppTranslocation/")
    }

    static var isInApplicationsFolder: Bool {
        let path = Bundle.main.bundlePath
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return path.hasPrefix("/Applications/") || path.hasPrefix(home + "/Applications/")
    }

    /// 起動し直すことにしたら true（そのあとは何もしないで終了を待つ）
    static func fixOnLaunch() -> Bool {
        // 起動し直したあとなら、もう一度起動し直すことはしない（くり返しを防ぐ）
        if CommandLine.arguments.contains(relaunchedFlag) {
            return false
        }
        if isTranslocated, let original = originalURL() {
            removeQuarantine(original)
            relaunch(at: original)
            return true
        }
        if !isInApplicationsFolder {
            return offerMoveToApplications()
        }
        return false
    }

    /// 一時的な場所で起動しているとき、本来の場所を調べる
    static func originalURL() -> URL? {
        typealias Function = @convention(c) (CFURL, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFURL>?
        guard let handle = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY),
              let symbol = dlsym(handle, "SecTranslocateCreateOriginalPathForURL") else {
            return nil
        }
        let function = unsafeBitCast(symbol, to: Function.self)
        guard let result = function(Bundle.main.bundleURL as CFURL, nil) else { return nil }
        return result.takeRetainedValue() as URL
    }

    /// 「ダウンロードしたもの」の印を外す（これがあると一時的な場所で起動される）
    static func removeQuarantine(_ url: URL) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        process.arguments = ["-dr", "com.apple.quarantine", url.path]
        try? process.run()
        process.waitUntilExit()
    }

    /// 今のKaiClipが終わったら、指定した場所のKaiClipを起動する
    static func relaunch(at url: URL) {
        let pid = ProcessInfo.processInfo.processIdentifier
        let script = """
        while kill -0 "$1" 2>/dev/null; do sleep 0.2; done
        open "$2" --args \(relaunchedFlag)
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, "kaiclip-relaunch", String(pid), url.path]
        try? process.run()
        DispatchQueue.main.async {
            NSApp.terminate(nil)
        }
    }

    /// アプリケーションフォルダの外（ダウンロードフォルダなど）で起動したとき、移動するか聞く
    private static func offerMoveToApplications() -> Bool {
        let alert = NSAlert()
        alert.messageText = "KaiClipを「アプリケーション」フォルダに移動しますか？"
        alert.informativeText = "今は「アプリケーション」フォルダの外から起動しています。移動しておくと、自動アップデートやログイン時の起動がちゃんと動きます。"
        alert.addButton(withTitle: "移動して起動し直す")
        alert.addButton(withTitle: "このまま使う")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return false }

        let fm = FileManager.default
        let source = Bundle.main.bundleURL
        let destination = URL(fileURLWithPath: "/Applications/KaiClip.app")
        do {
            if fm.fileExists(atPath: destination.path) {
                try fm.trashItem(at: destination, resultingItemURL: nil)
            }
            try fm.moveItem(at: source, to: destination)
        } catch {
            let failed = NSAlert()
            failed.messageText = "移動できませんでした"
            failed.informativeText = "Finderで、KaiClipを「アプリケーション」フォルダにドラッグしてから、そちらを開いてください。\n\n（\(error.localizedDescription)）"
            failed.addButton(withTitle: "OK")
            failed.runModal()
            return false
        }
        removeQuarantine(destination)
        relaunch(at: destination)
        return true
    }
}
