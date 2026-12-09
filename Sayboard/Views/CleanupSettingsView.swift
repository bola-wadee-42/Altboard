import SwiftUI

struct CleanupSettingsView: View {

  var body: some View {
    Form {
      Section {
        Toggle("Spoken Punctuation", isOn: self.$spokenCommands)
        Toggle("End with Punctuation", isOn: self.$endPunctuation)
        Toggle("Remove Fillers", isOn: self.$removeFillers)
        Toggle("Collapse Repeated Words", isOn: self.$collapseRepeats)
      } header: {
        Text("Cleanup")
      } footer: {
        Text(
          "Say the punctuation and it is typed: \"تمام نقطة\" becomes \"تمام.\" and \"سطر جديد\" starts a new line. \"امسح\" or \"scratch that\" drops what you just said. Words like نقطة and period are only treated as punctuation at the end of a phrase, so ordinary sentences keep their meaning. End with Punctuation adds one closing mark — ؟ for a question, . otherwise — only when a dictation trails off without one; your words are never changed."
        )
      }

      Section {
        Toggle("Tidy Arabic Text", isOn: self.$tidyArabic)
        Toggle("Western Digits", isOn: self.$westernDigits)
      } header: {
        Text("Arabic")
      } footer: {
        Text(
          "Tidy Arabic Text removes stray spacing before Arabic punctuation and drops the tatweel character. Western Digits turns ١٢٣ into 123."
        )
      }

      Section {
        Toggle("Dictation Sounds", isOn: self.$sounds)
      } footer: {
        Text("A short click when recording starts and stops, so you know the microphone is live without looking at the screen.")
      }

      Section {
        Toggle("Bias the Model with Snippets", isOn: self.$promptBiasing)
        NavigationLink {
          SnippetsView()
        } label: {
          Text("Edit Snippets")
        }
      } header: {
        Text("Accuracy")
      } footer: {
        Text(
          "Whisper reads your snippet triggers and replacements before it transcribes, which helps it spell the names and words you use. Leave it off if your snippets are long sentences rather than names."
        )
      }

      Section("Examples") {
        ForEach(Self.examples) { example in
          VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: example.said)
              .font(.callout)
              .foregroundStyle(.secondary)
            Text(verbatim: example.typed)
              .font(.callout)
          }
        }
      }
    }
    .navigationTitle("Dictation Cleanup")
    .navigationBarTitleDisplayMode(.inline)
  }

  private struct Example: Identifiable {
    let id: String
    let said: String
    let typed: String
  }

  private static let examples: [Example] = [
    Example(id: "period", said: "المشروع خلص نقطة", typed: "المشروع خلص."),
    Example(id: "fillers", said: "اممم أنا رايح الشغل امم الساعة سبعة", typed: "أنا رايح الشغل الساعة سبعة"),
    Example(id: "correction", said: "الاجتماع الساعة عشرة امسح الاجتماع اتأجل", typed: "الاجتماع اتأجل"),
    Example(id: "newline", said: "بعتلك الملف سطر جديد شكرا", typed: "بعتلك الملف\nشكرا"),
  ]

  @AppStorage(SharedKey.spokenCommandsEnabled, store: UserDefaults(suiteName: AppGroup.identifier))
  private var spokenCommands = false
  @AppStorage(SharedKey.endPunctuationEnabled, store: UserDefaults(suiteName: AppGroup.identifier))
  private var endPunctuation = true
  @AppStorage(SharedKey.fillerRemovalEnabled, store: UserDefaults(suiteName: AppGroup.identifier))
  private var removeFillers = false
  @AppStorage(SharedKey.repeatCollapseEnabled, store: UserDefaults(suiteName: AppGroup.identifier))
  private var collapseRepeats = false
  @AppStorage(SharedKey.arabicTidyEnabled, store: UserDefaults(suiteName: AppGroup.identifier))
  private var tidyArabic = false
  @AppStorage(SharedKey.westernDigitsEnabled, store: UserDefaults(suiteName: AppGroup.identifier))
  private var westernDigits = false
  @AppStorage(SharedKey.dictationSoundsEnabled, store: UserDefaults(suiteName: AppGroup.identifier))
  private var sounds = true
  @AppStorage(SharedKey.whisperPromptBiasingEnabled, store: UserDefaults(suiteName: AppGroup.identifier))
  private var promptBiasing = false
}
