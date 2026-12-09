import Combine
import Foundation

/// Speech-model state for BolaBoard 1.23.0: there is exactly one speech model, Apple's
/// on-device Arabic recogniser, and it needs no download — it is part of iOS. This service
/// keeps the API the rest of the app was built against (selection, "downloaded" state,
/// usable-model sync) but reports Apple Arabic as always present and makes every
/// download/delete operation a no-op. The Whisper download machinery that used to live
/// here (manifest, background downloads, disk reserve) was removed with the models.
@MainActor
final class ModelDownloadService: ObservableObject {

  init() {
    self.verifyExistingModels()
  }

  static let downloadProgressCeiling = 0.95

  static let loadingAnimationStep = 0.001
  static let loadingAnimationIntervalMs = 200

  @Published var variantStates = [ModelVariant: ModelDownloadState]()
  @Published var selectedVariant: ModelVariant = SharedSettings().selectedVariant

  weak var modelLoader: (any ModelLoading)?

  var hasUsableModel: Bool {
    self.isDownloaded(SharedSettings().selectedVariant)
  }

  var activeModelFolderURL: URL? {
    nil
  }

  var downloadedVariants: Set<ModelVariant> {
    Set(ModelVariant.allCases.filter { self.isDownloaded($0) })
  }

  func state(for variant: ModelVariant) -> ModelDownloadState {
    self.variantStates[variant] ?? .downloaded
  }

  func isDownloaded(_ variant: ModelVariant) -> Bool {
    self.state(for: variant) == .downloaded
  }

  func selectVariant(_ variant: ModelVariant) {
    SharedSettings().selectedVariant = variant
    self.selectedVariant = variant
    self.syncHasUsableModel()
  }

  func modelFolderURL(for _: ModelVariant) -> URL? {
    nil
  }

  func verifyExistingModels() {
    for variant in ModelVariant.allCases {
      self.variantStates[variant] = .downloaded
    }
    self.ensureValidSelection()
    self.syncHasUsableModel()
  }

  func ensureValidSelection() {
    self.selectedVariant = SharedSettings().selectedVariant
  }

  func startDownload(variant _: ModelVariant) {}

  func cancelDownload(variant _: ModelVariant) {}

  func deleteModel(variant _: ModelVariant) {}

  func dismissError(variant _: ModelVariant) {}

  func resumeInterruptedDownloadIfNeeded() {}

  func checkForInterruptedDownloadOnLaunch() {}

  func autoSelectIfNeeded(variant: ModelVariant) {
    self.selectVariant(variant)
  }

  func syncHasUsableModel() {
    SharedSettings().hasUsableModel = self.hasUsableModel
  }

  func resetToNotDownloaded(variant _: ModelVariant) {}

  func removeVariantFromPersistence(_: ModelVariant) {}
}
