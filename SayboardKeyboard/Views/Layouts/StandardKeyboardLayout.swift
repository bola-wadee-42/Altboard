import SwiftUI

struct StandardKeyboardLayout: View {

  let proxy: KeyboardProxy

  @ObservedObject var keyboardState: KeyboardState

  var body: some View {
    VStack(spacing: 0) {
      KeyboardStatusStrip(
        keyboardState: self.keyboardState,
        onContentHeightChange: self.proxy.setStatusStripHeight,
      )
      VStack(spacing: 8.5.kbScaled) {
        self.micRow
        KeyboardBottomRow(proxy: self.proxy, metrics: self.chrome, keyboardState: self.keyboardState)
      }
    }
  }

  private var chrome: KeyboardChromeMetrics {
    KeyboardChromeMetrics(keyboardState: self.keyboardState)
  }

  private var micRow: some View {
    ZStack(alignment: .bottom) {
      self.sideButtons
      MicButtonWithPulse(sizing: .standard, proxy: self.proxy, keyboardState: self.keyboardState)
        .padding(.bottom, 6.kbScaled)
    }
    .padding(.horizontal, 4.kbScaled)
  }

}

extension StandardKeyboardLayout {
  private var sideButtons: some View {
    HStack(alignment: .bottom, spacing: KeyboardChromeMetrics.buttonSpacing) {
      KeyButton(
        content: .systemImage("gearshape"),
        fixedWidth: self.chrome.sideButtonWidth,
        fillOnPress: true,
        firesHaptic: false,
      ) {
        if let url = DeepLink.settingsURL { self.proxy.openURL(url) }
      }
      if self.keyboardState.selectedVariantSupportsTranslation {
        TranslateToggleButton(fixedWidth: self.chrome.sideButtonWidth, keyboardState: self.keyboardState)
          .transition(.opacity.combined(with: .scale))
      }
      if self.keyboardState.hasFullAccess {
        KeyButton(
          content: .systemImage("doc.on.clipboard"),
          fixedWidth: self.chrome.sideButtonWidth,
          fillOnPress: true,
          firesHaptic: false,
        ) {
          KeyboardClipboard.refresh(into: self.keyboardState, capturePasteboard: true)
          self.keyboardState.showLLMActions = false
          self.keyboardState.showClipboardHistory.toggle()
        }
      }
      Spacer()
      KeyButton(
        content: .systemImage("delete.left"),
        fixedWidth: self.chrome.sideButtonWidth,
        fillOnPress: true,
      ) {
        self.proxy.deleteBackward()
      }
    }
    .animation(.easeInOut(duration: 0.35), value: self.keyboardState.selectedVariantSupportsTranslation)
  }
}
