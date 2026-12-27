import Foundation

/// The end of a process that may have used TDLib (PsychQuant/che-msg#57).
public enum ProcessExit {
    /// Flushes standard output and standard error and ends the process with `status`, without `atexit`
    /// functions and C++ static destructors.
    ///
    /// TDLibKit's receive thread calls `td_receive` until the process is gone, also after TDLib has closed. After
    /// an ordinary `exit` it can be inside TDLib while the static objects it uses are destroyed. Call this only
    /// when TDLib has closed, or has been given up on.
    public static func leave(status: Int32) -> Never {
        fflush(stdout)
        fflush(stderr)
        _exit(status)
    }
}
