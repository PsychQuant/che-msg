// The SDK imports the legacy prompt key as a mutable C global. We only read it.
@preconcurrency import ApplicationServices
import Foundation

/// The OS evaluates the responsible process, which can differ across MCP hosts.
/// Never infer a grant from a previous invocation or from the request itself.
package enum LinePermission {
    static let bundleID = "jp.naver.line.mac"

    struct Status: Encodable {
        let target: String
        var requested: Bool
        var status: String
        var needsGuidance: Bool { requested && !granted }
        var granted: Bool { status == "granted" }
    }

    static func evaluate(request: Bool, targeted: Bool,
                         check: (String?, Bool) -> Bool) -> Status {
        let target = targeted ? bundleID : nil
        let granted = check(target, false)
        let prompt = !granted && request
        let allowed = granted || (prompt && check(target, true))
        return Status(target: target ?? "system", requested: prompt,
                      status: allowed ? "granted" : "accessibility_required")
    }

    private static func status(request: Bool) -> Status {
        let targeted: Bool
        if #available(macOS 27.3, *) { targeted = true } else { targeted = false }
        return evaluate(request: request, targeted: targeted) { target, prompt in
            var options: [String: Any] = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt]
            if #available(macOS 27.3, *), let target {
                options[kAXTrustedCheckOptionTargetBundleIdentifier as String] = target
            }
            return AXIsProcessTrustedWithOptions(options as CFDictionary)
        }
    }

    package static var granted: Bool { status(request: false).granted }

    /// A prompt is asynchronous. Keep this exact client alive for a bounded
    /// period, then report the actual decision, without retrying the prompt.
    package static func run(_ arguments: [String], guide: ((Bool) -> Void)? = nil) -> Int32? {
        guard arguments == ["--setup"] || arguments == ["--check-accessibility"] else { return nil }
        var result = status(request: arguments == ["--setup"])
        if result.needsGuidance {
            let message = result.target == "system"
                ? "已送出輔助使用請求。請在系統設定的「隱私權與安全性」核准執行此指令的程式。"
                : "已送出只限 LINE 的請求。若未跳出提示，請在「系統設定 → 隱私權與安全性 → 覆蓋系統與 App 防護」按＋，從「最近要求」中選擇執行此指令的程式，允許控制 LINE。"
            try? FileHandle.standardError.write(contentsOf: Data((message + "\n").utf8))
            if let guide {
                guide(result.target != "system")
            } else {
                let deadline = ContinuousClock.now + .seconds(90)
                while !granted && ContinuousClock.now < deadline {
                    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.5))
                }
            }
            if granted { result.status = "granted" }
        }
        guard let bytes = try? lineJSON(result) else { return 1 }
        print(String(decoding: bytes, as: UTF8.self))
        return result.granted ? 0 : 3
    }
}
