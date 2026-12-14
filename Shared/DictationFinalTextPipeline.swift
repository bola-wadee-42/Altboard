import Foundation

/// The one final-text pipeline both dictation paths call (1.29.0, M2),
/// so in-keyboard dictation can never drift from the app path's output:
/// sanitize → writing style → cleanup → snippet expansion. Insertion
/// spacing and copy-to-clipboard happen at the insert site, in that
/// order, on both paths.
enum DictationFinalTextPipeline {

  static func process(
    _ rawText: String,
    style: WritingStyle,
    cleanupOptions: DictationCleanup.Options,
    snippets: [Snippet],
  ) -> String {
    let sanitized = TextSanitizer.sanitize(rawText)
    let formatted = TextStyleFormatter.format(sanitized, style: style)
    let cleaned = DictationCleanup.apply(formatted, options: cleanupOptions)
    return SnippetExpander.expand(cleaned, snippets: snippets)
  }
}
