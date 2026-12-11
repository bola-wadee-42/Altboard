import Foundation

/// The keyboard extension's own ring buffer (1.26.0): lifecycle and memory
/// events from inside the extension process, kept in the shared defaults so
/// Settings > Copy Diagnostics can show them next to the dictation trace.
///
/// Why this exists: on 2026-12-11 Bola reported the keyboard hanging while
/// typing and iOS falling back to Apple's keyboard, then BolaBoard coming
/// back — the classic extension jetsam kill — but the diagnostics he sent
/// could not confirm or refute it: the footprint line measures the host
/// app, and nothing anywhere recorded the extension's footprint or a single
/// memory warning. Now the next hang leaves evidence: every line carries
/// the extension's own resident footprint at that moment.
///
/// Writes are deliberately rare (process load, appearance/disappearance only
/// when the footprint moved materially, memory warnings) so the buffer
/// covers days, not minutes, and never adds work to the typing path.
enum KeyboardTrace {

  private static let limit = 40

  /// Append one event, stamped with the time and this process's footprint.
  static func add(_ event: String) {
    var lines = SharedSettings().keyboardTrace
    lines.append("\(Self.stamp()) \(event) footprint=\(ProcessFootprint.residentMB())MB")
    if lines.count > Self.limit {
      lines.removeFirst(lines.count - Self.limit)
    }
    SharedSettings().keyboardTrace = lines
  }

  static func text() -> String {
    let lines = SharedSettings().keyboardTrace
    return lines.isEmpty ? "none" : lines.joined(separator: "\n")
  }

  private static let formatter: DateFormatter = {
    let value = DateFormatter()
    value.dateFormat = "MM-dd HH:mm:ss"
    return value
  }()

  private static func stamp() -> String {
    self.formatter.string(from: Date())
  }
}
