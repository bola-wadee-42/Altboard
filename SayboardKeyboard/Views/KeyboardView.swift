import SwiftUI
import UIKit

extension UIColor {
  static let keyBackground = UIColor { traits in
    traits.userInterfaceStyle == .dark ? .systemGray4 : .white
  }

  static let keyPressedBackground = UIColor { traits in
    traits.userInterfaceStyle == .dark ? .systemGray2 : .systemGray4
  }

  // MARK: Typing keyboard theme (Gboard-style, matched to Bola's reference screenshot)

  /// The dark charcoal the whole typing keyboard sits on in dark mode.
  static let typingBackground = UIColor { traits in
    traits.userInterfaceStyle == .dark
      ? UIColor(red: 0.125, green: 0.129, blue: 0.141, alpha: 1)
      : UIColor(red: 0.847, green: 0.859, blue: 0.878, alpha: 1)
  }

  static let typingKeyBackground = UIColor { traits in
    traits.userInterfaceStyle == .dark
      ? UIColor(red: 0.235, green: 0.251, blue: 0.263, alpha: 1)
      : .white
  }

  static let typingKeyPressedBackground = UIColor { traits in
    traits.userInterfaceStyle == .dark
      ? UIColor(red: 0.373, green: 0.388, blue: 0.408, alpha: 1)
      : UIColor(red: 0.725, green: 0.745, blue: 0.780, alpha: 1)
  }

  /// Toolbar, bottom-row and other non-letter keys sit a shade deeper than letter keys.
  static let typingFunctionKeyBackground = UIColor { traits in
    traits.userInterfaceStyle == .dark
      ? UIColor(red: 0.169, green: 0.180, blue: 0.200, alpha: 1)
      : UIColor(red: 0.749, green: 0.769, blue: 0.800, alpha: 1)
  }

  /// The big blue circular return key from the reference screenshot — same blue in both modes.
  static let typingReturnKeyBackground = UIColor(
    red: 0.239, green: 0.510, blue: 0.957, alpha: 1,
  )
}

extension View {
  func keyPressTransition(isPressed: Bool) -> some View {
    self.transaction(value: isPressed) { transaction in
      transaction.animation = isPressed ? nil : .easeOut(duration: 0.02)
    }
  }
}

enum KeyShape {
  case pill
  case rounded
}

extension View {
  @MainActor
  func keyBackground(shape: KeyShape, fill: Color, isPressed: Bool) -> some View {
    self.background {
      Group {
        switch shape {
        case .pill:
          Capsule(style: .continuous).fill(fill)
        case .rounded:
          RoundedRectangle(cornerRadius: KeyboardChromeMetrics.keyCornerRadius, style: .continuous).fill(fill)
        }
      }
      .keyPressTransition(isPressed: isPressed)
    }
  }
}

struct KeyboardProxy {
  let insertText: (String) -> Void
  let insertSpace: () -> Void
  let deleteBackward: () -> Void
  let deleteAll: () -> Void
  /// Stage 3 of hold-to-delete: remove the previous word and the space before it.
  let deletePreviousWord: () -> Void
  /// The text in front of the caret, for the suggestion engine's current-word
  /// tracking. Read after a mutation; never on the render path.
  let textBeforeInput: () -> String?
  /// Delete `count` characters in front of the caret, then insert `text`.
  /// Autocorrect and suggestion taps replace the current word through here.
  let replaceTextBeforeInput: (_ count: Int, _ text: String) -> Void
  /// True in fields where suggestions and autocorrect must stay out of the way:
  /// email/URL fields and password or one-time-code fields.
  let autocorrectSuppressed: () -> Bool
  /// The host field's capitalization wish (1.28.0), for English
  /// auto-capitalization. Read from key handlers, never on render.
  let capitalizationMode: () -> CapitalizationMode
  let advanceToNextInputMode: () -> Void
  let openURL: (URL) -> Void
  let startDictation: () -> Void
  let stopDictation: () -> Void
  let cancelDictation: () -> Void
  let resolveHost: () -> Void
  let adjustTextPosition: (Int) -> Void
  let setActionBarVisible: (Bool) -> Void
  let setStatusStripHeight: (CGFloat) -> Void
  /// The in-keyboard size control changed the size: re-apply the height constraint
  /// at the new scale so the resize is live, without reopening the keyboard.
  let keyboardSizeChanged: () -> Void
}

enum SetupBlocker {
  case fullAccessMissing
  case sharedChannelMissing
  case micDenied

  var icon: String {
    switch self {
    case .fullAccessMissing: "lock.open"
    case .sharedChannelMissing: "exclamationmark.triangle"
    case .micDenied: "mic.slash"
    }
  }

  var message: LocalizedStringKey {
    switch self {
    case .fullAccessMissing: "Full Access is disabled. Open the BolaBoard app for setup instructions"
    case .sharedChannelMissing:
      "This install is missing the shared channel between BolaBoard and its keyboard, so dictation can't work. Reinstall BolaBoard (choose Keep App Extensions) to fix it"
    case .micDenied: "Microphone is disabled. Allow BolaBoard microphone access to recognize your speech"
    }
  }

  var buttonTitle: LocalizedStringKey {
    switch self {
    case .fullAccessMissing: "Open Settings"
    case .sharedChannelMissing: "Open BolaBoard"
    case .micDenied: "Open Settings"
    }
  }

  var linkURL: URL? {
    switch self {
    case .fullAccessMissing: nil
    case .sharedChannelMissing: DeepLink.settingsURL
    case .micDenied: DeepLink.setupMicURL
    }
  }

  /// Which blocker, if any, replaces the whole keyboard. A missing shared
  /// channel is deliberately NOT one (1.25.2): SideStore's provisioning profile
  /// grants no application-groups entitlement at all, so the channel cannot
  /// exist under a SideStore install — and 1.25.1's full-screen blocker took
  /// plain typing away with it, leaving him without his keyboard at all. The
  /// missing channel now gates dictation only: this returns nil, the typing
  /// keyboard renders, and the mic button shows the sharedChannelMissing
  /// notice when tapped. The mic flag is also unreadable without the container,
  /// so micDenied must not fire in that state either — it would lie.
  static func fullScreenBlocker(
    hasFullAccess: Bool,
    hasSharedChannel: Bool,
    isMicrophoneAuthorized: Bool,
  ) -> SetupBlocker? {
    if !hasFullAccess {
      .fullAccessMissing
    } else if !hasSharedChannel {
      nil
    } else if !isMicrophoneAuthorized {
      .micDenied
    } else {
      nil
    }
  }
}

struct RectKeyStyle: ButtonStyle {
  var fixedWidth: CGFloat?
  var shape = KeyShape.rounded
  var pressEffect = true
  var fillOnPress = false
  var pressedBinding: Binding<Bool>?
  /// Theme overrides (typing keyboard). Nil keeps the standard keyboard colours.
  var fillColor: Color?
  var pressedFillColor: Color?
  var keyHeight: CGFloat?

  func makeBody(configuration: Configuration) -> some View {
    let showPressed = configuration.isPressed && self.pressEffect
    let fill = showPressed
      ? (self.pressedFillColor ?? Color(.keyPressedBackground))
      : (self.fillColor ?? Color(.keyBackground))
    return configuration.label
      .symbolVariant(self.fillOnPress && configuration.isPressed ? .fill : .none)
      .contentTransition(.identity)
      .transaction(value: configuration.isPressed) { $0.animation = nil }
      .foregroundStyle(.primary)
      .frame(maxWidth: self.fixedWidth ?? .infinity)
      .frame(width: self.fixedWidth, height: self.keyHeight ?? KeyboardChromeMetrics.keyHeight)
      .keyBackground(shape: self.shape, fill: fill, isPressed: showPressed)
      .onChange(of: configuration.isPressed) { _, new in
        self.pressedBinding?.wrappedValue = new
      }
  }
}

struct KeyboardView: View {

  let proxy: KeyboardProxy

  @ObservedObject var keyboardState: KeyboardState

  var body: some View {
    if self.keyboardState.showSharedChannelNotice {
      // The mic was tapped while the shared channel is missing (1.25.2): show
      // the honest notice, with Got It taking him straight back to typing.
      VStack(spacing: 0) {
        BlockerPrompt(blocker: .sharedChannelMissing)
        Button {
          self.keyboardState.showSharedChannelNotice = false
        } label: {
          Text("Got It")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 20.kbScaled)
            .frame(minHeight: 40.kbScaled)
            .background(.blue, in: Capsule())
        }
        .padding(.bottom, 8.kbScaled)
        KeyboardBottomRow(
          proxy: self.proxy,
          metrics: KeyboardChromeMetrics(keyboardState: self.keyboardState),
          keyboardState: self.keyboardState,
        )
      }
      .onAppear { self.proxy.setStatusStripHeight(0) }
      .environment(\.keyboardHapticsEnabled, self.keyboardState.keyboardHapticsEnabled)
    } else if let blocker = self.activeBlocker {
      VStack(spacing: 0) {
        BlockerPrompt(blocker: blocker)
        KeyboardBottomRow(
          proxy: self.proxy,
          metrics: KeyboardChromeMetrics(keyboardState: self.keyboardState),
          keyboardState: self.keyboardState,
        )
      }
      .onAppear { self.proxy.setStatusStripHeight(0) }
      .environment(\.keyboardHapticsEnabled, self.keyboardState.keyboardHapticsEnabled)
        } else {
      Group {
        switch self.keyboardState.keyboardKind {
        case .standard:
          StandardKeyboardLayout(proxy: self.proxy, keyboardState: self.keyboardState)
        case .extended:
          ExtendedKeyboardLayout(proxy: self.proxy, keyboardState: self.keyboardState)
        case .typing:
          TypingKeyboardLayout(proxy: self.proxy, keyboardState: self.keyboardState)
        }
      }
      .padding(.top, 14.5.kbScaled)
      .background {
        if self.keyboardState.keyboardKind == .typing {
          Color(.typingBackground)
            .ignoresSafeArea()
        }
      }
      .overlay(alignment: .top) {
        if self.keyboardState.showClipboardHistory, self.keyboardState.keyboardKind != .typing {
          ClipboardBar(
            keyboardState: self.keyboardState,
            onSelect: { text in
              self.keyboardState.showClipboardHistory = false
              self.proxy.insertText(text)
            },
          )
          .padding(.top, 8.kbScaled)
          .transition(.identity)
        }
      }
      .onChange(of: self.keyboardState.showClipboardHistory) { _, visible in
        if self.keyboardState.keyboardKind != .typing {
          self.proxy.setActionBarVisible(visible)
        }
      }
      .onChange(of: self.keyboardState.isRecording) { _, isRecording in
        if isRecording {
          self.keyboardState.showClipboardHistory = false
        }
      }
      .onAppear {
        self.keyboardState.openURLAction = { [openURL] url in
          openURL(url)
        }
      }
      .environment(\.keyboardHapticsEnabled, self.keyboardState.keyboardHapticsEnabled)
    }
  }

  @Environment(\.openURL) private var openURL

  private var activeBlocker: SetupBlocker? {
    SetupBlocker.fullScreenBlocker(
      hasFullAccess: self.keyboardState.hasFullAccess,
      hasSharedChannel: self.keyboardState.hasSharedChannel,
      isMicrophoneAuthorized: self.keyboardState.isMicrophoneAuthorized,
    )
  }
}
