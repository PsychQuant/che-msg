import AppKit
import LineLocalReader

/// The only foreground UI owned by CheLineMCP. It is unreachable from
/// stdio, including the download tool. Never operate on System Settings.
@MainActor
final class SetupWindow: NSObject, NSWindowDelegate {
    private let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 480, height: 260),
                                styleMask: [.titled, .closable], backing: .buffered, defer: false)
    private let status = NSTextField(labelWithString: "等待系統核准…")
    private let deadline = ContinuousClock.now + .seconds(180)

    static func show(targeted: Bool) {
        guard CGSessionCopyCurrentDictionary() != nil,
              ProcessInfo.processInfo.environment["SSH_CONNECTION"] == nil else { return }
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        application.finishLaunching()
        let window = SetupWindow()
        window.present(targeted: targeted, in: application)
    }

    private func present(targeted: Bool, in app: NSApplication) {
        panel.title = "CheLineMCP 授權設定"
        panel.delegate = self
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        let title = NSTextField(labelWithString: "允許 CheLineMCP 操作 LINE")
        title.font = .systemFont(ofSize: 20, weight: .semibold)
        let instructions = targeted ? """
        1. 在「隱私權與安全性」開啟「覆蓋系統與 App 防護」。
        2. 按「＋」，在「最近要求」選取執行工具的程式。
        3. 按「選擇 App」，只選 LINE。無須覆蓋整部 Mac 的防護。
        """ : """
        請在「系統設定」的「隱私權與安全性」開啟「輔助使用」，允許執行此工具的程式。
        """
        let body = NSTextField(wrappingLabelWithString: instructions)
        body.font = .systemFont(ofSize: 14)
        let note = NSTextField(labelWithString: "只檢查權限，不會讀取對話、下載或傳送訊息。")
        note.textColor = .secondaryLabelColor
        let settings = NSButton(title: "開啟系統設定", target: self, action: #selector(openSettings))
        let refresh = NSButton(title: "重新檢查", target: self, action: #selector(recheck))
        let cancel = NSButton(title: "取消", target: self, action: #selector(stop))
        cancel.keyEquivalent = "\u{1b}"
        let buttons = NSStackView(views: [settings, refresh, cancel])
        buttons.orientation = .horizontal
        let stack = NSStackView(views: [title, body, note, status, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 15
        stack.translatesAutoresizingMaskIntoConstraints = false
        guard let content = panel.contentView else { return }
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            stack.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            body.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        app.activate(ignoringOtherApps: true)
        let timer = Timer(timeInterval: 0.5, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .modalPanel)
        defer { timer.invalidate(); panel.orderOut(nil) }
        if panel.isVisible {
            try? FileHandle.standardError.write(contentsOf: Data("CheLineMCP 授權視窗已開啟。\n".utf8))
        }
        app.runModal(for: panel)
    }

    @objc private func openSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"),
              NSWorkspace.shared.open(url) else {
            status.stringValue = "請從蘋果選單開啟「系統設定」。"
            return
        }
        status.stringValue = "設定完成後會自動確認。"
    }

    @objc private func recheck() {
        if LinePermission.granted { stop() }
        else { status.stringValue = "尚未核准。請確認已選到這次執行工具的程式及 LINE。" }
    }

    @objc private func tick() {
        if LinePermission.granted || ContinuousClock.now >= deadline { stop() }
    }

    @objc private func stop() { NSApp.stopModal() }

    func windowShouldClose(_ sender: NSWindow) -> Bool { stop(); return false }
}
