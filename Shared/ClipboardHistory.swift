import Foundation

/// One saved clipboard entry: a piece of text, or an image kept as a file in the App Group
/// container. Pinned entries are permanent — trimming only ever drops unpinned ones.
struct ClipboardItem: Codable, Identifiable, Equatable, Sendable {

  enum Kind: String, Codable, Sendable {
    case text
    case image
  }

  let id: UUID
  var kind: Kind
  var text: String?
  /// File name (not a full path) inside the App Group's ClipboardImages folder.
  var imageFileName: String?
  /// Hash of the image data, so copying the same screenshot twice does not duplicate it.
  var imageHash: Int?
  var isPinned: Bool
  var createdAt: Date
}

/// When the keyboard may read the pasteboard to capture into history
/// (1.27.0). Reading pasteboard *content* copied from another app makes
/// iOS show the "Allow Paste" prompt, and capturing on every keyboard
/// appearance meant Bola saw that prompt again and again just for
/// opening the keyboard after copying something. iOS offers no
/// silent-read API, so the fix is frequency and context, not
/// elimination: capture runs on his explicit action (tapping the
/// clipboard button / opening the clipboard panel), where the prompt
/// makes sense, and on keyboard appearance only if he turned on
/// «حفظ الحافظة تلقائيًا» in the app's Settings → Keyboard (default
/// off). Reloading the saved history never reads the pasteboard and
/// never prompts.
enum ClipboardCapturePolicy {

  /// - Parameters:
  ///   - autoCaptureEnabled: the app-Settings toggle (default off).
  ///   - explicitAction: he tapped the clipboard button / opened the
  ///     clipboard panel himself.
  static func shouldCapture(autoCaptureEnabled: Bool, explicitAction: Bool) -> Bool {
    explicitAction || autoCaptureEnabled
  }
}

/// The keyboard's real clipboard history (1.23.0): everything he copies while the keyboard
/// is in use is saved here — newest first, in the App Group so the app and the keyboard
/// share it — and he can pin the items that must stay forever. iOS gives a keyboard no
/// background pasteboard monitoring, so capture happens when he opens the clipboard
/// panel (or on keyboard appearance, only with auto-capture on — see
/// ClipboardCapturePolicy); that is a system limit, not an app choice. Nothing leaves
/// the device.
enum ClipboardHistory {

  static let maximumUnpinnedItems = 50
  static let maximumTextLength = 4000

  // MARK: - Reading

  static func entries(defaults: UserDefaults? = nil) -> [ClipboardItem] {
    let store = self.store(defaults)
    guard let data = store.data(forKey: self.storageKey) else {
      // Migrate the pre-1.23 plain string list, if any.
      let legacy = store.stringArray(forKey: self.legacyKey) ?? []
      return legacy.map {
        ClipboardItem(id: UUID(), kind: .text, text: $0, imageFileName: nil, imageHash: nil, isPinned: false, createdAt: Date())
      }
    }
    // Decode cache (1.26.0): this runs on every keyboard appearance and
    // panel open, and 50 entries of up to 4,000 characters is a JSON decode
    // worth not repeating when the stored bytes have not changed. The
    // comparison is a memcmp; a write from either process changes the bytes
    // and misses the cache, so the list can never go stale.
    self.cacheLock.lock()
    if let cached = self.cachedEntries, cached.data == data {
      self.cacheLock.unlock()
      return cached.entries
    }
    self.cacheLock.unlock()
    let decoded = (try? JSONDecoder().decode([ClipboardItem].self, from: data)) ?? []
    self.cacheLock.lock()
    self.cachedEntries = (data: data, entries: decoded)
    self.cacheLock.unlock()
    return decoded
  }

  // Guarded by cacheLock on every access.
  private nonisolated(unsafe) static var cachedEntries: (data: Data, entries: [ClipboardItem])?
  private static let cacheLock = NSLock()

  /// Text-only view kept for the standard/extended layouts' clipboard bar.
  static func items(defaults: UserDefaults? = nil) -> [String] {
    self.entries(defaults: defaults).compactMap { $0.kind == .text ? $0.text : nil }
  }

  // MARK: - Recording

  static func record(_ text: String, defaults: UserDefaults? = nil) {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, trimmed.count <= Self.maximumTextLength else { return }
    var list = self.entries(defaults: defaults)
    list.removeAll { $0.kind == .text && $0.text == trimmed }
    list.insert(
      ClipboardItem(id: UUID(), kind: .text, text: trimmed, imageFileName: nil, imageHash: nil, isPinned: false, createdAt: Date()),
      at: 0,
    )
    self.save(self.trimmed(list), defaults: defaults)
  }

  /// Saves an image (PNG/JPEG data) as a history entry and returns the new item, or the
  /// existing one if the same image is already saved.
  @discardableResult
  static func recordImage(data: Data, defaults: UserDefaults? = nil) -> ClipboardItem? {
    guard !data.isEmpty, let directory = self.imagesDirectory() else { return nil }
    let hash = data.hashValue
    var list = self.entries(defaults: defaults)
    if let existing = list.first(where: { $0.kind == .image && $0.imageHash == hash }) {
      return existing
    }
    let id = UUID()
    let fileName = "\(id.uuidString).img"
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      try data.write(to: directory.appendingPathComponent(fileName), options: .atomic)
    } catch {
      return nil
    }
    let item = ClipboardItem(
      id: id, kind: .image, text: nil, imageFileName: fileName, imageHash: hash, isPinned: false, createdAt: Date(),
    )
    list.insert(item, at: 0)
    self.save(self.trimmed(list), defaults: defaults)
    return item
  }

  static func imageData(for item: ClipboardItem) -> Data? {
    guard let fileName = item.imageFileName, let directory = self.imagesDirectory() else { return nil }
    return try? Data(contentsOf: directory.appendingPathComponent(fileName))
  }

  // MARK: - Editing

  static func setPinned(_ pinned: Bool, id: UUID, defaults: UserDefaults? = nil) {
    var list = self.entries(defaults: defaults)
    guard let index = list.firstIndex(where: { $0.id == id }) else { return }
    list[index].isPinned = pinned
    self.save(list, defaults: defaults)
  }

  static func delete(id: UUID, defaults: UserDefaults? = nil) {
    let list = self.entries(defaults: defaults)
    if let item = list.first(where: { $0.id == id }), let fileName = item.imageFileName,
       let directory = self.imagesDirectory() {
      try? FileManager.default.removeItem(at: directory.appendingPathComponent(fileName))
    }
    self.save(list.filter { $0.id != id }, defaults: defaults)
  }

  static func clear(defaults: UserDefaults? = nil) {
    if let directory = self.imagesDirectory() {
      try? FileManager.default.removeItem(at: directory)
    }
    self.store(defaults).removeObject(forKey: self.storageKey)
    self.store(defaults).removeObject(forKey: self.legacyKey)
  }

  // MARK: - Storage

  private static let storageKey = "clipboardHistoryItems"
  private static let legacyKey = "clipboardHistory"

  private static func save(_ list: [ClipboardItem], defaults: UserDefaults?) {
    guard let data = try? JSONEncoder().encode(list) else { return }
    self.store(defaults).set(data, forKey: self.storageKey)
  }

  /// Keeps every pinned item, plus the newest unpinned ones up to the cap.
  private static func trimmed(_ list: [ClipboardItem]) -> [ClipboardItem] {
    var unpinnedCount = 0
    return list.filter { item in
      if item.isPinned { return true }
      unpinnedCount += 1
      return unpinnedCount <= Self.maximumUnpinnedItems
    }
  }

  private static func imagesDirectory() -> URL? {
    AppGroup.containerURL?.appendingPathComponent("ClipboardImages", isDirectory: true)
  }

  private static func store(_ defaults: UserDefaults?) -> UserDefaults {
    defaults ?? AppGroup.sharedDefaults ?? .standard
  }
}
