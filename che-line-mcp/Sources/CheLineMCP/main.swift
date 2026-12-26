import CheLineMCPCore
import Foundation
import LineLocalReader

let usage = """
CheLineMCP [--setup | --check-accessibility | --check | --verify-native | --native | --exports [--read-only | 絕對路徑] | --background [絕對路徑] | --version | --help]
  不加參數        啟動 Path 0 唯讀 stdio MCP，只提供診斷。
  --setup         主動請求輔助使用權限。macOS 27.3 起只請求 LINE，不執行匯出。
  --check-accessibility  檢查權限，不要求授權。
  --check         確認 LINE 已關閉後檢查檔頭，不讀取對話。
  --verify-native 唯讀驗證本機來源及指定測試聊天室，不印出訊息。受阻時結束碼為 3。
  --native        驗證後啟動 stdio MCP，僅開放已核對範圍。失敗時只提供診斷。
  --exports       提供五項本機查詢、聊天清單搜尋與單次背景下載。只有呼叫下載工具時才會操作 LINE。
  --exports --read-only 或指定絕對路徑時只查詢，不提供下載。
  --background    查詢單一原始匯出檔及本機已確認的更新，不操作 LINE。
  --version       顯示版本。
  --help          顯示此說明。
"""

let arguments = Array(CommandLine.arguments.dropFirst())
func invalidUsage() -> Never {
    try? FileHandle.standardError.write(contentsOf: Data((usage + "\n").utf8))
    exit(2)
}

if let code = LinePermission.run(arguments, guide: { SetupWindow.show(targeted: $0) }) { exit(code) }

do {
    switch arguments {
    case []: try await LineServer.run()
    case ["--check"]: print(String(decoding: try LineServer.check(), as: UTF8.self))
    case ["--verify-native"]:
        let result = try LineServer.verifyNative()
        print(String(decoding: result.report, as: UTF8.self))
        if !result.ready { exit(3) }
    case ["--native"]: try await LineServer.run(native: true)
    case ["--exports"]: try await LineServer.runExports(allowDownload: true)
    case ["--exports", "--read-only"]: try await LineServer.runExports()
    case ["--background"]: try await LineServer.runBackground()
    case let args where args.count == 2 && ["--exports", "--background"].contains(args[0]):
        let path = args[1]
        guard path.hasPrefix("/"), path != "/",
              path.split(separator: "/").allSatisfy({ $0 != ".." && $0 != "." }),
              !path.split(separator: "/").isEmpty else { invalidUsage() }
        let source = URL(fileURLWithPath: path)
        if args[0] == "--background" { try await LineServer.runBackground(base: source) }
        else { try await LineServer.runExports(root: source) }
    case ["--version"]: print("\(LineServer.name) \(LineServer.version)")
    case ["--help"], ["-h"]: print(usage)
    default: invalidUsage()
    }
} catch {
    try? FileHandle.standardError.write(contentsOf: Data("無法完成 LINE 本機檢查或 MCP 連線。\n".utf8))
    exit(1)
}
