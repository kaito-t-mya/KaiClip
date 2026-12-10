import AppKit
import Security
import KaiClipCore

/// 新しい版の確認と、入れ替え・再起動
final class Updater {
    static let shared = Updater()

    private let releaseBase = "https://github.com/kaito-t-mya/KaiClip/releases"
    private var timer: Timer?
    private(set) var available: UpdateCandidate?
    private(set) var isInstalling = false

    var currentBuild: Int {
        Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
    }

    // MARK: 確認

    func start() {
        // 起動してしばらくしてから1回、そのあと12時間ごと
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            self?.check(userInitiated: false)
        }
        let timer = Timer(timeInterval: 12 * 60 * 60, repeats: true) { [weak self] _ in
            self?.check(userInitiated: false)
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func check(userInitiated: Bool) {
        guard userInitiated || AppSettings.shared.autoCheckUpdates else { return }

        var tags = ["latest"]
        if AppSettings.shared.receiveBeta { tags.append("beta") }

        let group = DispatchGroup()
        let lock = NSLock()
        var found: [UpdateCandidate] = []
        var failed = false

        for tag in tags {
            guard let url = URL(string: "\(releaseBase)/download/\(tag)/version.json") else { continue }
            group.enter()
            let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
            URLSession.shared.dataTask(with: request) { data, response, _ in
                defer { group.leave() }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                lock.lock()
                defer { lock.unlock() }
                if status == 200, let data, let info = try? JSONDecoder().decode(UpdateInfo.self, from: data) {
                    found.append(UpdateCandidate(info: info, tag: tag))
                } else if status != 404 {
                    // 404 は「まだその種類の版がない」だけなので失敗扱いしない
                    failed = true
                }
            }.resume()
        }

        group.notify(queue: .main) { [weak self] in
            guard let self else { return }
            let best = UpdateChooser.best(current: self.currentBuild, candidates: found)
            self.available = best

            if let best {
                let defaults = UserDefaults.standard
                let notifiedBuild = defaults.integer(forKey: "lastNotifiedUpdateBuild")
                // 自動確認のときは、同じ版のお知らせは1回だけ
                if userInitiated || notifiedBuild < best.info.build {
                    defaults.set(best.info.build, forKey: "lastNotifiedUpdateBuild")
                    self.prompt(best)
                }
            } else if userInitiated {
                self.showMessage(
                    failed ? "アップデートを確認できませんでした" : "最新版を使っています",
                    failed ? "インターネットにつながっているか確認して、もう一度試してください。" : "バージョン \(AppActions.versionString)"
                )
            }
        }
    }

    /// メニューから「新しい版があります」を押したとき
    func promptAvailable() {
        if let available { prompt(available) }
    }

    private func prompt(_ candidate: UpdateCandidate) {
        let alert = NSAlert()
        let kind = candidate.tag == "beta" ? "試作版" : "新しい版"
        alert.messageText = "KaiClipの\(kind)があります（\(candidate.info.version)）"
        var text = "今のバージョン：\(AppActions.versionString)"
        if let notes = candidate.info.notes, !notes.isEmpty {
            text += "\n\n変更点：\n\(notes)"
        }
        text += "\n\n「今すぐアップデート」を押すと、自動で入れ替えて起動し直します（数秒で終わります）。"
        alert.informativeText = text
        alert.addButton(withTitle: "今すぐアップデート")
        alert.addButton(withTitle: "あとで")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            install(candidate)
        }
    }

    // MARK: 入れ替え

    private func install(_ candidate: UpdateCandidate) {
        guard !isInstalling else { return }

        if let reason = selfUpdateBlocker() {
            fallbackToDownloadPage(candidate, reason: reason)
            return
        }
        guard let zipURL = URL(string: "\(releaseBase)/download/\(candidate.tag)/KaiClip.zip") else { return }

        isInstalling = true
        URLSession.shared.downloadTask(with: zipURL) { [weak self] tempURL, response, error in
            guard let self else { return }
            let result: Result<URL, UpdateError>
            if let tempURL, (response as? HTTPURLResponse)?.statusCode == 200 {
                result = self.prepare(downloadedZip: tempURL)
            } else {
                result = .failure(.message("ダウンロードできませんでした（\(error?.localizedDescription ?? "通信エラー")）"))
            }
            DispatchQueue.main.async {
                self.isInstalling = false
                switch result {
                case .success(let newApp):
                    self.replaceAndRelaunch(with: newApp, candidate: candidate)
                case .failure(let error):
                    self.fallbackToDownloadPage(candidate, reason: error.text)
                }
            }
        }.resume()
    }

    enum UpdateError: Error {
        case message(String)
        var text: String {
            switch self { case .message(let s): return s }
        }
    }

    /// 解凍して、同じ鍵で署名された本物のKaiClipか確認する
    private func prepare(downloadedZip: URL) -> Result<URL, UpdateError> {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("KaiClipUpdate-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
            let zip = work.appendingPathComponent("KaiClip.zip")
            try fm.moveItem(at: downloadedZip, to: zip)

            let extracted = work.appendingPathComponent("extracted", isDirectory: true)
            let ditto = Process()
            ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            ditto.arguments = ["-x", "-k", zip.path, extracted.path]
            try ditto.run()
            ditto.waitUntilExit()
            guard ditto.terminationStatus == 0 else {
                return .failure(.message("ファイルを解凍できませんでした"))
            }

            let newApp = extracted.appendingPathComponent("KaiClip.app", isDirectory: true)
            guard fm.fileExists(atPath: newApp.path) else {
                return .failure(.message("ダウンロードしたファイルにKaiClipが入っていませんでした"))
            }
            guard Bundle(url: newApp)?.bundleIdentifier == Bundle.main.bundleIdentifier else {
                return .failure(.message("ダウンロードしたアプリがKaiClipではありませんでした"))
            }
            guard isSignedLikeMe(newApp) else {
                return .failure(.message("ダウンロードしたアプリの署名を確認できませんでした"))
            }
            return .success(newApp)
        } catch {
            return .failure(.message("準備中にエラーが起きました（\(error.localizedDescription)）"))
        }
    }

    /// 自分と同じ鍵（同じ署名の条件）で署名されているか
    private func isSignedLikeMe(_ appURL: URL) -> Bool {
        guard let requirement = myDesignatedRequirement() else { return false }
        var newCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(appURL as CFURL, SecCSFlags(), &newCode) == errSecSuccess,
              let newCode else { return false }
        return SecStaticCodeCheckValidity(newCode, SecCSFlags(), requirement) == errSecSuccess
    }

    private func myDesignatedRequirement() -> SecRequirement? {
        var selfCode: SecCode?
        guard SecCodeCopySelf(SecCSFlags(), &selfCode) == errSecSuccess, let selfCode else { return nil }
        var staticSelf: SecStaticCode?
        guard SecCodeCopyStaticCode(selfCode, SecCSFlags(), &staticSelf) == errSecSuccess, let staticSelf else { return nil }
        var requirement: SecRequirement?
        guard SecCodeCopyDesignatedRequirement(staticSelf, SecCSFlags(), &requirement) == errSecSuccess else { return nil }
        return requirement
    }

    /// 自動で入れ替えられない理由（なければ nil）
    private func selfUpdateBlocker() -> String? {
        let bundlePath = Bundle.main.bundlePath
        if bundlePath.contains("/AppTranslocation/") {
            return "KaiClipが「アプリケーション」フォルダ以外から起動されています"
        }
        let parent = (bundlePath as NSString).deletingLastPathComponent
        if !FileManager.default.isWritableFile(atPath: parent) {
            return "「\(parent)」に書き込む権限がありません"
        }
        // 古い版（専用の鍵で署名されていない版）は、署名の確認ができないので手動で
        guard let requirement = myDesignatedRequirement() else {
            return "今の版の署名を読み取れませんでした"
        }
        var text: CFString?
        SecRequirementCopyString(requirement, SecCSFlags(), &text)
        if !((text as String?) ?? "").contains("certificate leaf") {
            return "今の版は自動アップデートに対応していません"
        }
        return nil
    }

    private func replaceAndRelaunch(with newApp: URL, candidate: UpdateCandidate) {
        let current = Bundle.main.bundleURL.path
        let pid = ProcessInfo.processInfo.processIdentifier
        // KaiClipが終わるのを待って入れ替え、失敗したら元に戻してから起動する
        let script = """
        while kill -0 "$1" 2>/dev/null; do sleep 0.2; done
        BACKUP="$2.old-$$"
        if mv "$2" "$BACKUP"; then
          if mv "$3" "$2"; then
            rm -rf "$BACKUP"
          else
            mv "$BACKUP" "$2"
          fi
        fi
        xattr -dr com.apple.quarantine "$2" 2>/dev/null
        open "$2"
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, "kaiclip-update", String(pid), current, newApp.path]
        do {
            try process.run()
        } catch {
            fallbackToDownloadPage(candidate, reason: "入れ替えを始められませんでした（\(error.localizedDescription)）")
            return
        }
        HistoryStore.shared.saveNow()
        NSApp.terminate(nil)
    }

    private func fallbackToDownloadPage(_ candidate: UpdateCandidate, reason: String) {
        let alert = NSAlert()
        alert.messageText = "自動でアップデートできませんでした"
        alert.informativeText = """
        理由：\(reason)

        ダウンロードページを開くので、KaiClip.zip をダウンロードして、解凍したKaiClipを「アプリケーション」フォルダに上書きしてください。
        """
        alert.addButton(withTitle: "ダウンロードページを開く")
        alert.addButton(withTitle: "閉じる")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "\(releaseBase)/tag/\(candidate.tag)") {
            NSWorkspace.shared.open(url)
        }
    }

    private func showMessage(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
