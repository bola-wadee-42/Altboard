import Foundation

/// Snippet variables (1.28.0, feature harvest — idea from iBoard):
/// `{date}`, `{time}` and `{datetime}` inside a snippet replacement
/// expand to the current date/time when the snippet is inserted, in
/// Arabic (Egypt) formatting. Anything else in braces is left exactly
/// as written — a snippet is his text, not a template language.
enum SnippetVariables {

  static func expand(
    _ text: String,
    now: Date = Date(),
    locale: Locale = Locale(identifier: "ar_EG"),
  ) -> String {
    guard text.contains("{") else { return text }
    var result = text
    if result.contains("{datetime}") {
      result = result.replacingOccurrences(
        of: "{datetime}",
        with: Self.formatted(now, dateStyle: .medium, timeStyle: .short, locale: locale),
      )
    }
    if result.contains("{date}") {
      result = result.replacingOccurrences(
        of: "{date}",
        with: Self.formatted(now, dateStyle: .medium, timeStyle: .none, locale: locale),
      )
    }
    if result.contains("{time}") {
      result = result.replacingOccurrences(
        of: "{time}",
        with: Self.formatted(now, dateStyle: .none, timeStyle: .short, locale: locale),
      )
    }
    return result
  }

  private static func formatted(
    _ date: Date,
    dateStyle: DateFormatter.Style,
    timeStyle: DateFormatter.Style,
    locale: Locale,
  ) -> String {
    let formatter = DateFormatter()
    formatter.locale = locale
    formatter.dateStyle = dateStyle
    formatter.timeStyle = timeStyle
    return formatter.string(from: date)
  }
}
