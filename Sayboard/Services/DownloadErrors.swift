import Foundation

/// Errors from fetching the (now historical) model manifest. Kept because the
/// download-error mapping still recognises it; the manifest machinery itself was
/// removed in 1.25.1 when Apple Speech became the only, download-free engine.
enum ManifestError: LocalizedError {
  case invalidURL
  case networkError(Error)
  case decodingError(Error)

  var errorDescription: String? {
    switch self {
    case .invalidURL:
      "Invalid manifest URL"
    case .networkError(let error):
      "Network error fetching manifest: \(error.localizedDescription)"
    case .decodingError(let error):
      "Failed to decode manifest: \(error.localizedDescription)"
    }
  }
}

/// Maps a model-download failure to the plain message shown on the model card. This used
/// to live in the speech download service; the Qwen downloads are the ones that need it now.
func localizedDownloadError(_ error: Error) -> LocalizedStringResource {
  if case R2DownloadError.appTooOldForModel = error {
    return "Update BolaBoard to use this model."
  }
  if isOutOfSpaceError(error) {
    return "Not enough storage space. Free up space and try again."
  }
  if error is R2DownloadError {
    return "Download failed. Tap Retry to try again."
  }
  if error is ManifestError {
    return "Could not reach model server. Check your connection and try again."
  }
  let nsError = error as NSError
  if nsError.domain == NSURLErrorDomain {
    switch nsError.code {
    case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost:
      return "No internet connection. Check your network and try again."
    case NSURLErrorTimedOut:
      return "Download timed out. Try again later."
    default:
      return "Network error. Check your connection and try again."
    }
  }
  return "Download failed. Tap Retry to try again."
}

private func isOutOfSpaceError(_ error: Error) -> Bool {
  let posixStorageFull = 28

  func matches(_ error: Error, depth: Int) -> Bool {
    guard depth <= 4 else { return false }

    switch error {
    case R2DownloadError.extractionRanOutOfSpace, R2DownloadError.insufficientDiskSpace:
      return true
    case R2DownloadError.extractionFailed(let underlying), R2DownloadError.downloadFailed(let underlying):
      if matches(underlying, depth: depth + 1) { return true }
    default:
      break
    }

    let nsError = error as NSError
    if nsError.domain == NSPOSIXErrorDomain, nsError.code == posixStorageFull { return true }
    if nsError.domain == NSCocoaErrorDomain, nsError.code == NSFileWriteOutOfSpaceError { return true }
    if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? Error {
      return matches(underlying, depth: depth + 1)
    }
    return false
  }

  return matches(error, depth: 0)
}
