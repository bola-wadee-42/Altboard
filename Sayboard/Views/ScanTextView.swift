import PhotosUI
import SwiftUI
import UIKit
import Vision

/// Reads the text off a photo with Vision and hands it over the same way a dictation is handed
/// over, so the keyboard can paste it anywhere. Everything stays on the phone.
struct ScanTextView: View {

  var body: some View {
    Form {
      Section {
        PhotosPicker(selection: self.$pickedItem, matching: .images) {
          Label("Choose a Photo", systemImage: "photo.on.rectangle")
        }
      } footer: {
        Text("Pick a photo of a page, a sign or a screenshot. Arabic and English are both read, and the photo and the text stay on this phone.")
      }

      if self.isReading {
        Section {
          HStack(spacing: 8) {
            ProgressView()
            Text("Reading the photo")
              .foregroundStyle(.secondary)
          }
        }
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
          Text("Send to Keyboard puts the text where BolaBoard's dictation goes, so the next time you open the keyboard you can insert it with one tap.")
        }
      }
    }
    .navigationTitle("Scan Text")
    .navigationBarTitleDisplayMode(.inline)
    .onChange(of: self.pickedItem) { _, item in
      guard let item else { return }
      Task { await self.read(item) }
    }
  }

  @State private var pickedItem: PhotosPickerItem?
  @State private var isReading = false
  @State private var recognizedText = ""
  @State private var errorMessage: String?
  @State private var copiedNotice = false
  @State private var sentNotice = false

  private func read(_ item: PhotosPickerItem) async {
    self.isReading = true
    self.copiedNotice = false
    self.sentNotice = false
    defer { self.isReading = false }

    guard
      let data = try? await item.loadTransferable(type: Data.self),
      let image = UIImage(data: data)
    else {
      self.errorMessage = "That photo could not be opened."
      self.recognizedText = ""
      return
    }

    let text = TextRecognizer.recognize(in: image)
    self.recognizedText = text
    self.errorMessage = text.isEmpty
      ? "No text found in that photo. Try again with more light and the page filling the frame."
      : nil
  }
}

enum TextRecognizer {

  static func recognize(in image: UIImage) -> String {
    guard let cgImage = image.cgImage else { return "" }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true
    request.recognitionLanguages = self.preferredLanguages()
    let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
    do {
      try handler.perform([request])
    } catch {
      return ""
    }
    return (request.results ?? [])
      .compactMap { $0.topCandidates(1).first?.string }
      .joined(separator: "\n")
      .trimmingCharacters(in: .whitespacesAndNewlines)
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
