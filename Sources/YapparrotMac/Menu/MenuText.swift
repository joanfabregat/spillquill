import Foundation

enum MenuText {
    /// One line, short enough for a menu.
    static func title(for transcript: String, limit: Int = 50) -> String {
        let line = transcript.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard line.count > limit else { return line }
        let start = line.prefix(limit - 1)
        return (start.last == " " ? start.dropLast() : start) + "…"
    }

    /// Breaks a long message into lines, because menus grow as wide as their longest item.
    static func wrapped(_ message: String, width: Int = 50) -> String {
        var lines: [String] = []
        for word in message.split(whereSeparator: \.isWhitespace) {
            if let last = lines.last, last.count + word.count < width {
                lines[lines.count - 1] = "\(last) \(word)"
            } else {
                lines.append(String(word))
            }
        }
        return lines.joined(separator: "\n")
    }
}
