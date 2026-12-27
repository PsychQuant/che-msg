import Foundation
import InstagramArchiveCore

exit(runInstagramArchive(Array(CommandLine.arguments.dropFirst()), environment: ProcessInfo.processInfo.environment))
