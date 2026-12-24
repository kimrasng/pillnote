import Flutter
import ImageIO
import UIKit
import Vision

enum PrescriptionOcrChannel {
  private static let queue = DispatchQueue(label: "pillnote.prescription_ocr", qos: .userInitiated)

  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "pillnote/prescription_ocr", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "recognizeText" else { result(FlutterMethodNotImplemented); return }
      guard let path = (call.arguments as? [String: Any])?["path"] as? String, !path.isEmpty else {
        result(FlutterError(code: "INVALID_IMAGE", message: "사진을 열지 못했어요.", details: nil))
        return
      }
      guard #available(iOS 16.0, *) else {
        result(FlutterError(code: "UNSUPPORTED_OS_VERSION", message: "iOS 16 이상에서 처방전 텍스트 인식을 지원해요.", details: nil))
        return
      }
      queue.async {
        let response = recognize(path: path)
        DispatchQueue.main.async { result(response) }
      }
    }
  }

  @available(iOS 16.0, *)
  private static func recognize(path: String) -> Any {
    guard let image = UIImage(contentsOfFile: path), let pixels = image.cgImage else {
      return FlutterError(code: "INVALID_IMAGE", message: "사진을 열지 못했어요.", details: nil)
    }
    let request = VNRecognizeTextRequest()
    request.revision = VNRecognizeTextRequestRevision3
    request.recognitionLanguages = ["ko-KR", "en-US"]
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true
    do {
      try VNImageRequestHandler(cgImage: pixels, orientation: orientation(image.imageOrientation)).perform([request])
      return (request.results ?? []).compactMap { observation -> [String: Any]? in
        guard let text = observation.topCandidates(1).first?.string else { return nil }
        let box = observation.boundingBox
        return [
          "text": text,
          "left": Double(box.minX), "top": Double(1 - box.maxY),
          "right": Double(box.maxX), "bottom": Double(1 - box.minY)
        ]
      }
    } catch {
      return FlutterError(code: "OCR_FAILED", message: "사진 속 글자를 읽지 못했어요.", details: nil)
    }
  }

  private static func orientation(_ value: UIImage.Orientation) -> CGImagePropertyOrientation {
    switch value {
    case .up: return .up
    case .down: return .down
    case .left: return .left
    case .right: return .right
    case .upMirrored: return .upMirrored
    case .downMirrored: return .downMirrored
    case .leftMirrored: return .leftMirrored
    case .rightMirrored: return .rightMirrored
    @unknown default: return .up
    }
  }
}
