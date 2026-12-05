import SwiftUI
import PhotosUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

// MARK: - Photo capture
// Guided angles: front, back, 4 sides, screen off, screen on, ports, keyboard.
// iOS: camera + photo library via PhotosPicker / UIImagePickerController.
// macOS: photo library / file import (no rear camera). The employee always
// reviews and confirms each photo before the report is sent — AI
// descriptions are suggestions only, never final.

struct PhotoAngles {
    static let all = ["front", "back", "side-top", "side-bottom", "side-left", "side-right",
                      "screen-off", "screen-on", "ports", "keyboard"]
    static func label(_ angle: String, lang: AppLanguage) -> String {
        let map: [String: (String, String)] = [
            "front": ("الأمام", "Front"), "back": ("الخلف", "Back"),
            "side-top": ("الجانب العلوي", "Top side"), "side-bottom": ("الجانب السفلي", "Bottom side"),
            "side-left": ("الجانب الأيسر", "Left side"), "side-right": ("الجانب الأيمن", "Right side"),
            "screen-off": ("الشاشة مطفية", "Screen off"), "screen-on": ("الشاشة مفتوحة", "Screen on"),
            "ports": ("المنافذ", "Ports"), "keyboard": ("الكيبورد", "Keyboard"),
        ]
        let v = map[angle] ?? (angle, angle)
        return lang == .arabic ? v.0 : v.1
    }
}

#if os(iOS)
struct PhotoPicker: UIViewControllerRepresentable {
    var sourceType: UIImagePickerController.SourceType = .camera
    var onImage: (Data) -> Void
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = sourceType
        p.delegate = context.coordinator
        p.allowsEditing = false
        return p
    }
    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onImage: onImage) }
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        var onImage: (Data) -> Void
        init(onImage: @escaping (Data) -> Void) { self.onImage = onImage }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            picker.dismiss(animated: true)
            if let img = info[.originalImage] as? UIImage,
               let data = img.jpegData(compressionQuality: 0.85) { onImage(data) }
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { picker.dismiss(animated: true) }
    }
}
#endif

// Cross-platform image data holder for the report view.
#if os(iOS)
typealias PlatformImage = UIImage
#else
typealias PlatformImage = NSImage
#endif
