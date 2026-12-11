import Foundation

/// A small ring buffer of the last dictation steps, kept in the shared defaults so the keyboard and
/// the app both write to it and Settings > Copy Diagnostics can show it. Release builds do not write
/// DiagnosticLog, so this is the only record of a dictation that fails on a real phone.
enum DictationTrace {

  private static let limit = 60

  static func add(_ event: String) {
    var lines = SharedSettings().dictationTrace
    let stamp = Self.stamp()
    lines.append("\(stamp) \(event)")
    if lines.count > Self.limit {
      lines.removeFirst(lines.count - Self.limit)
    }
    SharedSettings().dictationTrace = lines
    DiagnosticLog.write("trace: \(event)")
  }

  static func text() -> String {
    let lines = SharedSettings().dictationTrace
    return lines.isEmpty ? "none" : lines.joined(separator: "\n")
  }

  private static let formatter: DateFormatter = {
    let value = DateFormatter()
    value.dateFormat = "HH:mm:ss"
    return value
  }()

  private static func stamp() -> String {
    self.formatter.string(from: Date())
  }
}
