import SwiftUI
import UIKit
import Vision
import VisionKit

/// Takes a photo of a page, reads the text off it with Vision, and hands it over the same way a
/// dictation is handed over, so the keyboard can paste it anywhere.
struct ScanTextView: View {

  var body: some View {
    Form {
      Section {
        Button {
          self.isScanning = true
        } label: {
          Label("Scan a Page", systemImage: "doc.viewfinder")
        }
      } footer: {
        Text("Point the camera at a page and take the shot. Arabic and English are both read, and the photo and text stay on this phone.")
      }

      if let errorMessage = self.errorMessage {
        Section {
          Text(verbatim: errorMessage)
            .foregroundStyle(.secondary)
        }
      }

      if !self.recognizedText.isEmpty {
        Section("Recognised Text") {
          Text(verbatim: self.recognizedText)
        }
        Section {
          Button {
            UIPasteboard.general.string = self.recognizedText
            self.copiedNotice = true
          } label: {
            Label(self.copiedNotice ? "Copied" : "Copy", systemImage: "doc.on.doc")
          }
          Button {
            TranscriptionBridge.writeTranscription(self.recognizedText)
            self.sentNotice = true
          } label: {
            Label(self.sentNotice ? "Ready in the keyboard" : "Send to Keyboard", systemImage: "keyboard")
          }
        } footer: {
          Text("Send to Keyboard puts the text where Altboard's dictation goes, so the next time you open the keyboard you can insert it with one tap.")
        }
      }
    }
    .navigationTitle("Scan Text")
    .navigationBarTitleDisplayMode(.inline)
    .sheet(isPresented: self.$isScanning) {
      DocumentScanner { images in
        self.isScanning = false
        self.recognizedText = TextRecognizer.recognize(in: images)
        self.errorMessage = self.recognizedText.isEmpty ? "No text found in that photo. Try again with more light and the page filling the frame." : nil
        self.copiedNotice = false
        self.sentNotice = false
      }
      .ignoresSafeArea()
    }
  }

  @State private var isScanning = false
  @State private var recognizedText = ""
  @State private var errorMessage: String?
  @State private var copiedNotice = false
  @State private var sentNotice = false
}

enum TextRecognizer {

  static func recognize(in images: [UIImage]) -> String {
    var lines = [String]()
    for image in images {
      lines.append(contentsOf: self.recognize(in: image))
    }
    return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private static func recognize(in image: UIImage) -> [String] {
    guard let cgImage = image.cgImage else { return [] }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true
    request.recognitionLanguages = self.preferredLanguages()
    let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
    do {
      try handler.perform([request])
    } catch {
      return []
    }
    return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
  }

  /// Arabic first, then English, but only the languages this device's Vision build actually
  /// supports, otherwise the request fails and returns nothing at all.
  private static func preferredLanguages() -> [String] {
    let supported = (try? VNRecognizeTextRequest.supportedRecognitionLanguages(
      for: .accurate,
      revision: VNRecognizeTextRequestRevision3,
    )) ?? ["en-US"]
    let wanted = ["ar-SA", "ar", "en-US"]
    let available = wanted.filter { supported.contains($0) }
    return available.isEmpty ? ["en-US"] : available
  }
}

struct DocumentScanner: UIViewControllerRepresentable {

  let onFinish: ([UIImage]) -> Void

  func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
    let controller = VNDocumentCameraViewController()
    controller.delegate = context.coordinator
    return controller
  }

  func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

  func makeCoordinator() -> Coordinator {
    Coordinator(onFinish: self.onFinish)
  }

  final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {

    init(onFinish: @escaping ([UIImage]) -> Void) {
      self.onFinish = onFinish
    }

    func documentCameraViewController(
      _ controller: VNDocumentCameraViewController,
      didFinishWith scan: VNDocumentCameraScan,
    ) {
      // The delegate protocol is not main-actor isolated, but these callbacks only ever arrive on
      // the main thread, so say so once here instead of scattering hops.
      MainActor.assumeIsolated {
        var images = [UIImage]()
        for index in 0 ..< scan.pageCount {
          images.append(scan.imageOfPage(at: index))
        }
        controller.dismiss(animated: true)
        self.onFinish(images)
      }
    }

    func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
      MainActor.assumeIsolated {
        controller.dismiss(animated: true)
      }
    }

    func documentCameraViewController(
      _ controller: VNDocumentCameraViewController,
      didFailWithError error: Error,
    ) {
      MainActor.assumeIsolated {
        controller.dismiss(animated: true)
      }
    }

    private let onFinish: ([UIImage]) -> Void
  }
}
