import ImageIO
import UIKit

/// Downsampled thumbnails for clipboard-history image rows (1.26.0).
///
/// The row used to build `UIImage(data:)` from the stored file inside the
/// view body: a full-resolution decode (a screenshot is a ~12 MB bitmap)
/// repeated on every render, for every image row on screen — inside the
/// keyboard extension's jetsam budget, that alone can get the keyboard
/// killed and replaced by Apple's mid-typing. Now each image is decoded
/// once, at thumbnail size via ImageIO (the full bitmap never exists), and
/// kept in a small cache that iOS can purge under pressure and that a
/// memory warning empties outright.
@MainActor
enum ClipboardThumbnail {

  static func image(for item: ClipboardItem) -> UIImage? {
    guard let fileName = item.imageFileName else { return nil }
    if let cached = self.cache.object(forKey: fileName as NSString) {
      return cached
    }
    guard
      let data = ClipboardHistory.imageData(for: item),
      let source = CGImageSourceCreateWithData(data as CFData, nil),
      let thumbnail = CGImageSourceCreateThumbnailAtIndex(
        source,
        0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceThumbnailMaxPixelSize: 160,
          kCGImageSourceCreateThumbnailWithTransform: true,
        ] as CFDictionary,
      )
    else { return nil }
    let image = UIImage(cgImage: thumbnail)
    // Cost in bytes of the decoded thumbnail, so the cache's budget is real.
    let cost = thumbnail.width * thumbnail.height * 4
    self.cache.setObject(image, forKey: fileName as NSString, cost: cost)
    return image
  }

  static func shedCache() {
    self.cache.removeAllObjects()
  }

  private static let cache: NSCache<NSString, UIImage> = {
    let cache = NSCache<NSString, UIImage>()
    cache.countLimit = 24
    cache.totalCostLimit = 4 * 1_000_000
    return cache
  }()
}
