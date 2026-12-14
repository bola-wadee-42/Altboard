import SwiftUI

struct KeyboardSettingsView: View {

  @Binding var selectedKind: KeyboardKind

  var body: some View {
    Form {
      Section {
        Picker("Keyboard Type", selection: self.$selectedKind) {
          ForEach(KeyboardKind.allCases, id: \.self) { kind in
            Text(LocalizedStringKey(kind.displayNameKey)).tag(kind)
          }
        }
        Toggle("Haptic Feedback", isOn: self.$keyboardHapticsEnabled)
        if !self.needsInputModeSwitchKey {
          Toggle("Show Keyboard Switch Key", isOn: self.$showGlobeKey)
        }
      } footer: {
        if !self.needsInputModeSwitchKey {
          Text("Display an extra globe key on the keyboard. Your device already provides one, so this is optional.")
        }
      }
      Section {
        Toggle("“.” Shortcut", isOn: self.$periodShortcutEnabled)
      } footer: {
        Text("Double tapping the space bar will insert a period followed by a space.")
      }
      Section {
        Toggle("Auto-Capitalization", isOn: self.$autoCapitalizationEnabled)
      } footer: {
        Text("English sentence starts capitalize themselves. Tap shift for one capital, double-tap it for caps lock. Arabic is never changed.")
      }
      Section {
        Toggle("Suggestions", isOn: self.$suggestionBarEnabled)
        Toggle("Autocorrect", isOn: self.$autocorrectEnabled)
      } footer: {
        Text("While typing, a bar above the keyboard suggests words — Arabic from a built-in dictionary plus your own learned words, English from the system checker. Autocorrect replaces a mistyped word with the one clear correction when you type a space; words you use often are learned and never corrected. Dictation is never changed.")
      }
      Section {
        Toggle(isOn: self.$clipboardAutoCaptureEnabled) {
          Text(verbatim: "حفظ الحافظة تلقائيًا")
        }
      } footer: {
        Text(verbatim: "لما يكون شغال، الكيبورد بيحفظ اللي نسخته في سجل الحافظة أول ما يفتح — بس iOS هيطلب منك إذن اللصق كل مرة. وهو مقفول، الحفظ بيحصل بس لما تفتح لوحة الحافظة بنفسك، ومفيش طلب إذن وانت بتكتب.")
      }
      Section {
        Picker("Keyboard Size", selection: self.$keyboardSizeScale) {
          Text("Compact").tag(0.85)
          Text("Standard").tag(1.0)
          Text("Large").tag(1.15)
          Text("Extra Large").tag(1.3)
        }
      } footer: {
        Text("Makes the whole keyboard — keys included — bigger or smaller. Applies the next time the keyboard opens.")
      }
    }
    .navigationTitle("Keyboard")
    .navigationBarTitleDisplayMode(.inline)
  }

  @AppStorage(SharedKey.showGlobeKey, store: UserDefaults(suiteName: AppGroup.identifier))
  private var showGlobeKey = true
  @AppStorage(SharedKey.keyboardHapticsEnabled, store: UserDefaults(suiteName: AppGroup.identifier))
  private var keyboardHapticsEnabled = true
  @AppStorage(SharedKey.needsInputModeSwitchKey, store: UserDefaults(suiteName: AppGroup.identifier))
  private var needsInputModeSwitchKey = true
  @AppStorage(SharedKey.periodShortcutEnabled, store: UserDefaults(suiteName: AppGroup.identifier))
  private var periodShortcutEnabled = true
  @AppStorage(SharedKey.autoCapitalizationEnabled, store: UserDefaults(suiteName: AppGroup.identifier))
  private var autoCapitalizationEnabled = true
  @AppStorage(SharedKey.autocorrectEnabled, store: UserDefaults(suiteName: AppGroup.identifier))
  private var autocorrectEnabled = true
  @AppStorage(SharedKey.suggestionBarEnabled, store: UserDefaults(suiteName: AppGroup.identifier))
  private var suggestionBarEnabled = true
  @AppStorage(SharedKey.clipboardAutoCaptureEnabled, store: UserDefaults(suiteName: AppGroup.identifier))
  private var clipboardAutoCaptureEnabled = false
  @AppStorage(SharedKey.keyboardSizeScale, store: UserDefaults(suiteName: AppGroup.identifier))
  private var keyboardSizeScale = 1.0
}
