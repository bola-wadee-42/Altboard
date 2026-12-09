import SwiftUI
import UIKit

struct MainTabView: View {

  let isBehindOnboarding: Bool

  var body: some View {
    ZStack {
      self.tabsWithHandlers

      if let banner = self.activeBanner {
        self.bannerView(for: banner)
          .zIndex(1)
      }
    }
    .task {
      self.activeBanner = Self.initialBanner()
    }
    .onChange(of: self.isBehindOnboarding) { _, isBehind in
      if !isBehind { self.activeBanner = self.recheckBanner() }
    }
    .sheet(isPresented: self.$isScanPresented) {
      NavigationStack {
        ScanTextView()
          .toolbar {
            ToolbarItem(placement: .cancellationAction) {
              Button("Done") { self.isScanPresented = false }
            }
          }
      }
    }
  }

  private enum TabID: String {
    case history
    case models
    case settings
  }

  private enum SetupBanner {
    case sharedChannelMissing
    case micDenied
    case keyboardMissing
    case fullAccessMissing
    case newName

    var title: LocalizedStringKey {
      switch self {
      case .sharedChannelMissing: "Shared Channel Missing"
      case .micDenied: "No Microphone Access"
      case .keyboardMissing: "Keyboard Not Added"
      case .fullAccessMissing: "Full Access Required"
      case .newName: "We’re Now BolaBoard"
      }
    }

    var subtitle: LocalizedStringKey {
      switch self {
      case .sharedChannelMissing:
        "This install is missing the shared channel between BolaBoard and its keyboard, so dictation can't work. Reinstall BolaBoard (choose Keep App Extensions) to fix it."
      case .micDenied: "Enable microphone access so BolaBoard can hear you. Your audio never leaves your device."
      case .keyboardMissing: "BolaBoard needs to be added as a keyboard to use voice dictation in any app."
      case .fullAccessMissing: "BolaBoard needs Full Access to hear your voice from the keyboard."
      case .newName: "Nothing else changes. In your keyboard list, look for BolaBoard."
      }
    }
  }

  private static let settingsTabIndex = 2

  private static let defaultLanguage = AppLanguageConfig.fallback

  @EnvironmentObject private var permissionService: PermissionService
  @EnvironmentObject private var pipTutorialService: PiPTutorialService
  @AppStorage(SharedKey.appLanguage) private var appLanguage = defaultLanguage
  @Environment(\.scenePhase) private var scenePhase
  @SceneStorage("selectedTab") private var selectedTab = TabID.history.rawValue
  @State private var activeBanner: SetupBanner?
  @State private var settingsStackID = UUID()
  @State private var isScanPresented = false

  private var tabsWithHandlers: some View {
    Group {
      if #available(iOS 18.0, *) {
        self.liquidGlassTabs
      } else {
        self.legacyTabs
      }
    }
    .onOpenURL { url in
      self.handleTabDeepLink(url)
    }
    .onReceive(NotificationCenter.default.publisher(for: .dictationFailedNoMic)) { _ in
      guard !self.isBehindOnboarding else { return }
      self.resetSettingsStackIfIdle()
      self.selectedTab = TabID.history.rawValue
      self.activeBanner = .micDenied
    }
    .onReceive(self.permissionService.objectWillChange.receive(on: RunLoop.main)) { _ in
      self.recheckActiveBanner()
    }
    .background {
      TabBarTapInterceptor(settingsTabIndex: Self.settingsTabIndex) { }
    }
  }

  @available(iOS 18.0, *)
  private var liquidGlassTabs: some View {
    TabView(selection: self.$selectedTab) {
      Tab("History", image: "tab-history", value: TabID.history.rawValue) {
        NavigationStack {
          HistoryListView()
        }
      }

      Tab("Models", image: "tab-models", value: TabID.models.rawValue) {
        NavigationStack {
          ModelsView()
            .equatable()
        }
      }

      Tab("Settings", image: "tab-settings", value: TabID.settings.rawValue) {
        NavigationStack {
          SettingsView()
            .equatable()
        }
        .id(self.settingsStackID)
      }
    }
  }

  private var legacyTabs: some View {
    TabView(selection: self.$selectedTab) {
      NavigationStack {
        HistoryListView()
      }
      .tabItem {
        Label("History", image: "tab-history")
      }
      .tag(TabID.history.rawValue)

      NavigationStack {
        ModelsView()
          .equatable()
      }
      .tabItem {
        Label("Models", image: "tab-models")
      }
      .tag(TabID.models.rawValue)

      NavigationStack {
        SettingsView()
          .equatable()
      }
      .id(self.settingsStackID)
      .tabItem {
        Label("Settings", image: "tab-settings")
      }
      .tag(TabID.settings.rawValue)
    }
  }

  private static func initialBanner() -> SetupBanner? {
    let settings = SharedSettings()
    let checklist = SetupChecklist(
      microphoneGranted: settings.isMicrophoneAuthorized,
      keyboardAdded: PermissionService.isKeyboardAddedSync(),
      fullAccessGranted: PermissionService.hasFullAccessSync(),
      hasUsableModel: settings.hasUsableModel,
    )
    return Self.banner(for: checklist)
  }

  private static func banner(for checklist: SetupChecklist) -> SetupBanner? {
    guard UserDefaults.standard.bool(forKey: SharedKey.hasCompletedOnboarding) else { return nil }
    if NewNameNotice().isDue { return .newName }
    // Before the microphone check, exactly like the keyboard: with no App Group
    // container the mic flag is unreadable, so a mic warning would blame the wrong thing.
    if AppGroup.containerURL == nil { return .sharedChannelMissing }
    let postponed = OnboardingRecordStore().load().postponedSteps
    if !checklist.microphoneGranted, !postponed.contains(.microphone) { return .micDenied }
    if !checklist.keyboardAdded, !postponed.contains(.keyboard) { return .keyboardMissing }
    if !checklist.fullAccessGranted, !postponed.contains(.keyboard) { return .fullAccessMissing }
    return nil
  }

  private static func tutorialVideoForBanner(_ banner: SetupBanner) -> TutorialVideo? {
    switch banner {
    case .micDenied: .microphone
    case .keyboardMissing: .addKeyboard
    case .fullAccessMissing: .fullAccess
    case .sharedChannelMissing, .newName: nil
    }
  }

  private func recheckActiveBanner() {
    guard self.activeBanner != nil else { return }
    self.activeBanner = self.recheckBanner()
  }

  private func recheckBanner() -> SetupBanner? {
    let checklist = SetupChecklist(permissions: self.permissionService, hasUsableModel: SharedSettings().hasUsableModel)
    return Self.banner(for: checklist)
  }

  private func bannerView(for banner: SetupBanner) -> SetupBannerView {
    SetupBannerView(
      title: banner.title,
      subtitle: banner.subtitle,
      actions: self.bannerActions(for: banner),
      tutorial: self.tutorialView(for: banner),
    )
  }

  private func bannerActions(for banner: SetupBanner) -> [SetupBannerAction] {
    switch banner {
    case .sharedChannelMissing:
      [
        SetupBannerAction(title: "Got It", style: .primary) {
          self.activeBanner = nil
        }
      ]

    case .newName:
      [
        SetupBannerAction(title: "Continue", style: .primary) {
          NewNameNotice().markDone()
          self.activeBanner = self.recheckBanner()
        }
      ]

    case .micDenied, .keyboardMissing, .fullAccessMissing:
      [
        SetupBannerAction(title: "Open Settings", style: .primary) {
          self.activeBanner = nil
          if let video = Self.tutorialVideoForBanner(banner) {
            self.pipTutorialService.playTutorial(video, language: self.appLanguage, thenOpenSettings: true)
          } else {
            self.openSystemSettings()
          }
        }
      ]
    }
  }

  private func tutorialView(for banner: SetupBanner) -> AnyView? {
    switch banner {
    case .micDenied:
      AnyView(MicrophoneTutorialView())
    case .keyboardMissing:
      AnyView(FullAccessTutorialView(includeFullAccessRow: false))
    case .fullAccessMissing:
      AnyView(FullAccessTutorialView())
    case .sharedChannelMissing, .newName:
      nil
    }
  }

  private func openSystemSettings() {
    if let url = URL(string: UIApplication.openSettingsURLString) {
      UIApplication.shared.open(url)
    }
  }

  private func resetSettingsStackIfIdle() {
    guard self.scenePhase != .active || self.selectedTab != TabID.settings.rawValue else { return }
    self.settingsStackID = UUID()
  }

  private func handleTabDeepLink(_ url: URL) {
    guard url.scheme == DeepLink.scheme, !self.isBehindOnboarding else { return }
    switch url.host {
    case DeepLink.settingsHost:
      self.resetSettingsStackIfIdle()
      self.selectedTab = TabID.settings.rawValue

    case DeepLink.modelsHost:
      self.selectedTab = TabID.models.rawValue

    case DeepLink.setupMicHost:
      self.activeBanner = nil

    case DeepLink.scanHost:
      self.isScanPresented = true

    default:
      break
    }
  }
}

