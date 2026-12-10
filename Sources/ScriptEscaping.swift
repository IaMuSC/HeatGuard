import Foundation

public enum ScriptEscaping {
    /// Escapes a string for use as an AppleScript string literal.
    ///
    /// The original implementation interpolated text directly into
    /// `display notification "...", which allowed quotes, backslashes,
    /// and line endings to change the meaning of the generated script.
    public static func quoteAppleScriptString(_ string: String) -> String {
        var escaped = ""
        for character in string {
            switch character {
            case "\\": escaped += "\\\\"
            case "\"": escaped += "\\\""
            case "\n": escaped += "\\n"
            case "\r": escaped += "\\r"
            case "\t": escaped += "\\t"
            default: escaped.append(character)
            }
        }
        return "\"\(escaped)\""
    }

    /// Escapes a string for use as a POSIX shell argument.
    public static func quoteShellArgument(_ string: String) -> String {
        if string.isEmpty { return "''" }
        return "'" + string.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}