import Foundation
import CheTelegramBotMCPCore

do {
    let server = try await CheTelegramBotMCPServer()
    await server.run()
} catch {
    fputs("Error: \(error)\n", stderr)
    exit(1)
}
