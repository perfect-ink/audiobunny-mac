import Foundation

// MARK: - Privileged shell commands

/// Runs `command` with administrator privileges via AppleScript's `do shell
/// script … with administrator privileges`, which shows the standard macOS
/// password dialog. Only a fallback, for when the plain operation failed on
/// a folder only root can write to (most of /Library). Returns whether the
/// command succeeded.
@discardableResult
func runPrivilegedShell(_ command: String) -> Bool {
    let script = "do shell script \(appleScriptQuoted(command)) with administrator privileges"

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    process.arguments = ["-e", script]
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice

    guard (try? process.run()) != nil else { return false }
    process.waitUntilExit()
    return process.terminationStatus == 0
}

/// Wraps a path in single quotes for safe embedding in a shell command,
/// escaping any embedded single quotes.
func shellQuoted(_ path: String) -> String {
    "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

/// Escapes a (already shell-quoted) string for embedding inside an
/// AppleScript double-quoted string literal.
func appleScriptQuoted(_ command: String) -> String {
    let escaped = command
        .replacingOccurrences(of: "\\", with: "\\\\")
        .replacingOccurrences(of: "\"", with: "\\\"")
    return "\"\(escaped)\""
}
