import Foundation
import Testing
@testable import SlackWebLib

/// #176: a warning or error message that cannot be written is lost, and the
/// process goes on. Each case ended the test process before the fix.
/// Serialized: the signal's disposition belongs to the whole process.
@Suite("Diagnostics on a standard error that cannot be written", .serialized)
struct DiagnosticLineTests {
    @Test("a line is written with its newline")
    func written() throws {
        let pipe = Pipe()
        DiagnosticLine.write("warning: kept", to: pipe.fileHandleForWriting)
        try pipe.fileHandleForWriting.close()
        #expect(try pipe.fileHandleForReading.readToEnd() == Data("warning: kept\n".utf8))
    }

    @Test("a descriptor that is not open for writing loses the line")
    func readOnly() throws {
        DiagnosticLine.write("warning: lost", to: try #require(FileHandle(forReadingAtPath: "/dev/null")))
    }

    @Test("a pipe nobody reads loses the line, and the signal's disposition is put back")
    func abandonedPipe() throws {
        let runner = signal(SIGPIPE, SIG_DFL)  // whatever started the tests may ignore it
        defer { _ = signal(SIGPIPE, runner) }
        let pipe = Pipe()
        try pipe.fileHandleForReading.close()
        DiagnosticLine.write("warning: lost", to: pipe.fileHandleForWriting)
        // The pipe can be shared with other processes, so it carries no flag.
        #expect(fcntl(pipe.fileHandleForWriting.fileDescriptor, F_GETNOSIGPIPE) == 0)
        #expect(signal(SIGPIPE, SIG_DFL) == nil)  // SIG_DFL is the null function pointer
    }
}
