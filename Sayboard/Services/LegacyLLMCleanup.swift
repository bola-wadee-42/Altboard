import Foundation

/// One-time cleanup for the Qwen/LLM trial that shipped in 1.23.0 and was removed in
/// 1.24.0 at Bola's request (it made the app feel heavy). Anyone who downloaded a
/// Qwen model during the trial has 0.5–2.2 GB of GGUF files sitting in
/// Application Support/LLMModels; installing 1.24.0 over 1.23.0 keeps the app's
/// data container, so without this the files would stay as orphaned gigabytes
/// forever. This runs exactly once, on app launch, and touches nothing else —
/// clipboard history, settings and snippets all live elsewhere and survive.
enum LegacyLLMCleanup {

  private static let doneKey = "legacyLLMCleanupDone.v1"

  static func runOnceIfNeeded() {
    let defaults = UserDefaults.standard
    guard !defaults.bool(forKey: self.doneKey) else { return }
    // Mark done first: a failure below must never turn into a retry loop on
    // every launch. Worst case a partial folder remains, which is harmless.
    defaults.set(true, forKey: self.doneKey)

    let fm = FileManager.default
    if let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
      let modelsRoot = appSupport.appendingPathComponent("LLMModels", isDirectory: true)
      if fm.fileExists(atPath: modelsRoot.path) {
        try? fm.removeItem(at: modelsRoot)
      }
    }

    // Reset the LLM feature flags so the saved settings describe the app as it
    // now is: no usable model, nothing processing, feature off. The inert
    // LLM keys/types in SharedSettings stay for saved-data compatibility.
    let settings = SharedSettings()
    settings.hasUsableLLMModel = false
    settings.isLLMProcessing = false
    settings.llmEnabled = false
    settings.llmDownloadInProgressVariants = []
    settings.synchronize()
  }
}
